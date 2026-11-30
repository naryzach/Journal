package com.naryzach.journal.data.backup

import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.security.KeyStore
import java.security.cert.X509Certificate
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext

/** A NAS with a self-signed certificate: the one situation the certificate-pinning code exists for. */
class PinnedTlsTest {
    @get:Rule val tmp = TemporaryFolder()

    private lateinit var server: MockWebServer
    private lateinit var fingerprint: String

    @Before fun startHttpsServer() {
        val store = File(tmp.root, "server.p12")
        val keytool = File(System.getProperty("java.home"), "bin/keytool" + if (System.getProperty("os.name").orEmpty().startsWith("Windows")) ".exe" else "")
        val made = ProcessBuilder(
            keytool.path, "-genkeypair", "-alias", "nas", "-keyalg", "RSA", "-keysize", "2048", "-validity", "2",
            "-storetype", "PKCS12", "-keystore", store.path, "-storepass", "changeit", "-dname", "CN=localhost",
            "-ext", "san=dns:localhost,ip:127.0.0.1",
        ).redirectErrorStream(true).start().also { it.inputStream.readBytes() }.waitFor()
        assertEquals("keytool failed", 0, made)

        val keys = KeyStore.getInstance("PKCS12").apply { store.inputStream().use { load(it, "changeit".toCharArray()) } }
        fingerprint = PinnedTls.fingerprint(keys.getCertificate("nas") as X509Certificate)
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply { init(keys, "changeit".toCharArray()) }
        val ssl = SSLContext.getInstance("TLS").apply { init(kmf.keyManagers, null, null) }
        server = MockWebServer().apply { useHttps(ssl.socketFactory, false); start() }
    }

    @After fun stop() { server.shutdown() }

    private fun httpsUrl() = "https://localhost:${server.port}/"

    @Test fun `the fingerprint shown to the user is the server's real certificate`() {
        assertEquals(fingerprint, runBlocking { PinnedTls.fetchFingerprint(httpsUrl()) })
    }

    @Test fun `looking at the certificate sends no request and trusts nothing`() {
        runBlocking { PinnedTls.fetchFingerprint(httpsUrl()) }
        assertEquals("no HTTP request may reach the server while only inspecting", 0, server.requestCount)
    }

    @Test fun `a plain http address has no certificate to read`() {
        try {
            runBlocking { PinnedTls.fetchFingerprint("http://localhost:${server.port}/") }
            fail("expected a BackupException")
        } catch (e: BackupException) {
            assertTrue(e.message.orEmpty().contains("HTTPS"))
        }
    }

    @Test fun `an unreachable address says so instead of crashing`() {
        server.shutdown()
        try {
            runBlocking { PinnedTls.fetchFingerprint("https://localhost:${server.port}/") }
            fail("expected a BackupException")
        } catch (e: BackupException) {
            assertTrue(e.message.orEmpty().contains("reach"))
        }
    }

    @Test fun `without a pin a self-signed server is refused`() {
        server.enqueue(MockResponse().setBody("hi"))
        val plain = OkHttpClient.Builder().build()
        try {
            plain.newCall(Request.Builder().url(httpsUrl()).build()).execute().close()
            fail("a self-signed certificate must not be trusted by default")
        } catch (e: javax.net.ssl.SSLException) {
            // refused, as it should be
        }
    }

    @Test fun `the approved certificate is accepted and any other is refused`() {
        server.enqueue(MockResponse().setBody("hi"))
        val pinned = OkHttpClient.Builder().also { PinnedTls.apply(it, fingerprint) }.build()
        pinned.newCall(Request.Builder().url(httpsUrl()).build()).execute().use { assertEquals("hi", it.body?.string()) }

        server.enqueue(MockResponse().setBody("hi"))
        val wrong = OkHttpClient.Builder().also { PinnedTls.apply(it, "00:" + fingerprint.substring(3)) }.build()
        try {
            wrong.newCall(Request.Builder().url(httpsUrl()).build()).execute().close()
            fail("a different fingerprint must be refused")
        } catch (e: javax.net.ssl.SSLException) {
            assertFalse(e.message.isNullOrBlank())
        }
    }
}
