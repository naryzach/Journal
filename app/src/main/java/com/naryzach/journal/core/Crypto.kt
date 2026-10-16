package com.naryzach.journal.core

import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.security.GeneralSecurityException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

class WrongPassphraseException : Exception("That passphrase doesn't open this backup (or the file is damaged).")
class CorruptBackupException(message: String) : Exception(message)

/**
 * Passphrase encryption for backup files, so a copy sitting on a NAS or in a cloud drive is unreadable to anyone but you.
 *
 * Layout: `JRNLENC1` | iterations (4) | salt (16) | nonce prefix (7) | chunks. The key is PBKDF2-HMAC-SHA256 of the passphrase.
 * The file is split into 64 KiB chunks, each sealed with AES-256-GCM using the nonce `prefix | chunk counter | last-chunk flag`
 * and the header as associated data, so chunks cannot be reordered, dropped from the end, or spliced in from another file
 * without the tag check failing.
 */
object BackupCrypto {
    private val MAGIC = "JRNLENC1".toByteArray(Charsets.US_ASCII)
    private const val SALT = 16
    private const val PREFIX = 7
    private const val TAG = 16
    private const val CHUNK = 64 * 1024
    const val DEFAULT_ITERATIONS = 310_000

    fun isEncrypted(head: ByteArray): Boolean = head.size >= MAGIC.size && head.copyOf(MAGIC.size).contentEquals(MAGIC)

    val headerSize get() = MAGIC.size

    private fun deriveKey(passphrase: String, salt: ByteArray, iterations: Int): SecretKeySpec {
        val spec = PBEKeySpec(passphrase.toCharArray(), salt, iterations, 256)
        try {
            val bytes = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
            return SecretKeySpec(bytes, "AES")
        } finally {
            spec.clearPassword()
        }
    }

    private fun nonce(prefix: ByteArray, counter: Int, last: Boolean): ByteArray =
        ByteBuffer.allocate(12).put(prefix).putInt(counter).put(if (last) 1 else 0).array()

    fun encrypt(input: InputStream, output: OutputStream, passphrase: String, iterations: Int = DEFAULT_ITERATIONS) {
        require(passphrase.isNotEmpty()) { "A passphrase is required." }
        val random = SecureRandom()
        val salt = ByteArray(SALT).also(random::nextBytes)
        val prefix = ByteArray(PREFIX).also(random::nextBytes)
        val header = ByteBuffer.allocate(MAGIC.size + 4 + SALT + PREFIX).put(MAGIC).putInt(iterations).put(salt).put(prefix).array()
        output.write(header)
        val key = deriveKey(passphrase, salt, iterations)

        var current = readBlock(input, CHUNK)
        var counter = 0
        while (true) {
            val next = if (current.size == CHUNK) readBlock(input, CHUNK) else ByteArray(0)
            val last = next.isEmpty()
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(TAG * 8, nonce(prefix, counter, last)))
            cipher.updateAAD(header)
            output.write(cipher.doFinal(current))
            if (last) break
            current = next
            counter++
        }
        output.flush()
    }

    /** Decrypts into [output]. Throws [WrongPassphraseException] if the first chunk doesn't open, [CorruptBackupException] otherwise. */
    fun decrypt(input: InputStream, output: OutputStream, passphrase: String) {
        val fixed = MAGIC.size + 4 + SALT + PREFIX
        val header = ByteArray(fixed)
        try { readFully(input, header) } catch (e: EOFException) { throw CorruptBackupException("This file is too short to be a backup.") }
        if (!isEncrypted(header)) throw CorruptBackupException("This isn't an encrypted Journal backup.")
        val buf = ByteBuffer.wrap(header, MAGIC.size, header.size - MAGIC.size)
        val iterations = buf.getInt()
        if (iterations !in 1_000..5_000_000) throw CorruptBackupException("This backup's header is damaged.")
        val salt = ByteArray(SALT).also { buf.get(it) }
        val prefix = ByteArray(PREFIX).also { buf.get(it) }
        val key = deriveKey(passphrase, salt, iterations)

        var current = readBlock(input, CHUNK + TAG)
        if (current.size < TAG) throw CorruptBackupException("This backup is truncated.")
        var counter = 0
        while (true) {
            val next = if (current.size == CHUNK + TAG) readBlock(input, CHUNK + TAG) else ByteArray(0)
            val last = next.isEmpty()
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG * 8, nonce(prefix, counter, last)))
            cipher.updateAAD(header)
            val plain = try {
                cipher.doFinal(current)
            } catch (e: AEADBadTagException) {
                if (counter == 0) throw WrongPassphraseException()
                throw CorruptBackupException("This backup is damaged or incomplete (chunk $counter failed its check).")
            } catch (e: GeneralSecurityException) {
                if (counter == 0) throw WrongPassphraseException()
                throw CorruptBackupException("This backup is damaged or incomplete.")
            }
            output.write(plain)
            if (last) break
            current = next
            counter++
        }
        output.flush()
    }

    fun encryptBytes(data: ByteArray, passphrase: String, iterations: Int = DEFAULT_ITERATIONS): ByteArray =
        ByteArrayOutputStream().also { encrypt(data.inputStream(), it, passphrase, iterations) }.toByteArray()

    fun decryptBytes(data: ByteArray, passphrase: String): ByteArray =
        ByteArrayOutputStream().also { decrypt(data.inputStream(), it, passphrase) }.toByteArray()

    private fun readBlock(input: InputStream, size: Int): ByteArray {
        val buf = ByteArray(size)
        var n = 0
        while (n < size) {
            val r = input.read(buf, n, size - n)
            if (r < 0) break
            n += r
        }
        return if (n == size) buf else buf.copyOf(n)
    }

    private fun readFully(input: InputStream, into: ByteArray) {
        var n = 0
        while (n < into.size) {
            val r = input.read(into, n, into.size - n)
            if (r < 0) throw EOFException()
            n += r
        }
    }
}

/** Salted, slow hashing for the app PIN. The PIN itself is never stored. */
object PinHasher {
    private const val ITERATIONS = 120_000

    fun hash(pin: String, iterations: Int = ITERATIONS): String {
        val salt = ByteArray(16).also(SecureRandom()::nextBytes)
        return "$iterations:${Base64.getEncoder().encodeToString(salt)}:${Base64.getEncoder().encodeToString(derive(pin, salt, iterations))}"
    }

    fun verify(pin: String, stored: String): Boolean {
        val parts = stored.split(':')
        if (parts.size != 3) return false
        val iterations = parts[0].toIntOrNull() ?: return false
        val salt = runCatching { Base64.getDecoder().decode(parts[1]) }.getOrNull() ?: return false
        val expected = runCatching { Base64.getDecoder().decode(parts[2]) }.getOrNull() ?: return false
        return MessageDigest.isEqual(derive(pin, salt, iterations), expected)
    }

    private fun derive(pin: String, salt: ByteArray, iterations: Int): ByteArray {
        val spec = PBEKeySpec(pin.toCharArray(), salt, iterations, 256)
        try {
            return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }
}
