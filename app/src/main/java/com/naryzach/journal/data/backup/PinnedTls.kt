package com.naryzach.journal.data.backup

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.internal.tls.OkHostnameVerifier
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest
import java.security.KeyStore
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLException
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManager
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * NAS boxes commonly use self-signed certificates. Rather than switching certificate checks off,
 * the user can pin ONE specific certificate (by SHA-256 fingerprint) that they've looked at and approved;
 * any other invalid certificate is still rejected.
 */
object PinnedTls {
    fun fingerprint(cert: X509Certificate): String =
        MessageDigest.getInstance("SHA-256").digest(cert.encoded).joinToString(":") { "%02X".format(it) }

    private fun systemTrustManager(): X509TrustManager {
        val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        factory.init(null as KeyStore?)
        return factory.trustManagers.filterIsInstance<X509TrustManager>().first()
    }

    fun apply(builder: OkHttpClient.Builder, pinnedSha256: String) {
        if (pinnedSha256.isBlank()) return
        val system = systemTrustManager()
        val manager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) = system.checkClientTrusted(chain, authType)
            override fun getAcceptedIssuers(): Array<X509Certificate> = system.acceptedIssuers
            override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
                try {
                    system.checkServerTrusted(chain, authType)
                } catch (e: CertificateException) {
                    val leaf = chain.firstOrNull()
                    if (leaf == null || !fingerprint(leaf).equals(pinnedSha256, ignoreCase = true)) throw e
                }
            }
        }
        val context = SSLContext.getInstance("TLS").apply { init(null, arrayOf<TrustManager>(manager), null) }
        builder.sslSocketFactory(context.socketFactory, manager)
        builder.hostnameVerifier { host, session ->
            OkHostnameVerifier.verify(host, session) ||
                (session.peerCertificates.firstOrNull() as? X509Certificate)?.let { fingerprint(it).equals(pinnedSha256, ignoreCase = true) } == true
        }
    }

    /**
     * Connects to [url] and reports the server's leaf certificate fingerprint so the user can decide whether to trust it.
     *
     * It only performs the TLS handshake: no HTTP request, no credentials, no data. The trust manager used here can never
     * accept a certificate - it notes the one the server presents and then rejects it, so the handshake always ends in an
     * error that is deliberately ignored. (An empty "trust everything" manager would work too, but it is exactly the
     * pattern that security scanners, including Google Play's, treat as unsafe.)
     */
    suspend fun fetchFingerprint(url: String): String = withContext(Dispatchers.IO) {
        val parsed = url.toHttpUrlOrNull()
        if (parsed == null || !parsed.isHttps) throw BackupException("That address isn't using HTTPS, so there is no certificate to trust.")

        val inspector = CertificateInspector()
        val context = SSLContext.getInstance("TLS").apply { init(null, arrayOf<TrustManager>(inspector), null) }
        val plain = Socket()
        try {
            plain.connect(InetSocketAddress(parsed.host, parsed.port), 10_000)
            plain.soTimeout = 10_000
            val ssl = context.socketFactory.createSocket(plain, parsed.host, parsed.port, true) as SSLSocket
            try {
                ssl.startHandshake()
            } catch (_: SSLException) {
                // expected: the inspector always rejects, after recording the certificate
            }
        } catch (e: IOException) {
            if (inspector.leaf == null) throw BackupException("Couldn't reach that address to read its certificate (${e.message ?: "connection failed"}).")
        } finally {
            runCatching { plain.close() }
        }
        fingerprint(inspector.leaf ?: throw BackupException("The server didn't present a certificate."))
    }

    /** Records the server's certificate and then refuses it. It never trusts anything. */
    private class CertificateInspector : X509TrustManager {
        @Volatile var leaf: X509Certificate? = null
        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {
            throw CertificateException("Client certificates are not used.")
        }
        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
            leaf = chain.firstOrNull()
            throw CertificateException("Inspecting the certificate only; the connection is not trusted.")
        }
        override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
    }
}
