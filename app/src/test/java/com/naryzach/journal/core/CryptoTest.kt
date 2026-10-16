package com.naryzach.journal.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.util.Random

class CryptoTest {
    private val fast = 2_000 // iterations: the format stores it, so tests don't need the slow production value

    private fun data(n: Int) = ByteArray(n).also { Random(n.toLong()).nextBytes(it) }

    @Test fun round_trips_at_the_chunk_boundaries() {
        for (n in listOf(0, 1, 100, 65_535, 65_536, 65_537, 131_072, 200_000)) {
            val plain = data(n)
            val sealed = BackupCrypto.encryptBytes(plain, "correct horse", fast)
            assertTrue("encrypted $n", BackupCrypto.isEncrypted(sealed))
            assertArrayEquals("round trip $n", plain, BackupCrypto.decryptBytes(sealed, "correct horse"))
        }
    }

    @Test fun ciphertext_does_not_contain_the_plaintext_and_differs_each_time() {
        val plain = "my secret diary entry".repeat(50).toByteArray()
        val a = BackupCrypto.encryptBytes(plain, "pw", fast)
        val b = BackupCrypto.encryptBytes(plain, "pw", fast)
        assertFalse(String(a, Charsets.ISO_8859_1).contains("secret diary"))
        assertFalse(a.contentEquals(b))
    }

    @Test fun wrong_passphrase_is_reported_as_such() {
        val sealed = BackupCrypto.encryptBytes(data(1000), "right", fast)
        try {
            BackupCrypto.decryptBytes(sealed, "wrong")
            fail("should not open")
        } catch (e: WrongPassphraseException) {
            // expected
        }
    }

    @Test fun a_flipped_byte_anywhere_is_caught() {
        val sealed = BackupCrypto.encryptBytes(data(200_000), "pw", fast)
        for (pos in listOf(10, 30, 90_000, sealed.size - 5)) {
            val bad = sealed.copyOf().also { it[pos] = (it[pos].toInt() xor 0x01).toByte() }
            try {
                BackupCrypto.decryptBytes(bad, "pw")
                fail("tampering at $pos went unnoticed")
            } catch (e: WrongPassphraseException) {
            } catch (e: CorruptBackupException) {
            }
        }
    }

    @Test fun dropping_the_tail_is_caught() {
        val sealed = BackupCrypto.encryptBytes(data(200_000), "pw", fast)
        // cut exactly after the first chunk (header 35 bytes + 65536 + 16 tag)
        val truncated = sealed.copyOf(35 + 65_536 + 16)
        try {
            BackupCrypto.decryptBytes(truncated, "pw")
            fail("a truncated backup must not open")
        } catch (e: CorruptBackupException) {
        } catch (e: WrongPassphraseException) {
        }
    }

    @Test fun plain_data_is_not_mistaken_for_encrypted() {
        assertFalse(BackupCrypto.isEncrypted("PK\u0003\u0004zip".toByteArray()))
        assertFalse(BackupCrypto.isEncrypted(ByteArray(3)))
    }

    @Test fun random_garbage_is_rejected_cleanly() {
        try {
            BackupCrypto.decryptBytes(data(500), "pw")
            fail()
        } catch (e: CorruptBackupException) {
        }
    }
}

class PinHasherTest {
    @Test fun verifies_the_right_pin_only() {
        val h = PinHasher.hash("4821", iterations = 1_000)
        assertTrue(PinHasher.verify("4821", h))
        assertFalse(PinHasher.verify("4822", h))
        assertFalse(PinHasher.verify("", h))
    }

    @Test fun the_hash_is_salted_and_never_holds_the_pin() {
        val a = PinHasher.hash("1234", 1_000)
        val b = PinHasher.hash("1234", 1_000)
        assertTrue(a != b)
        assertFalse(a.contains("1234"))
    }

    @Test fun garbage_stored_values_do_not_verify_or_crash() {
        assertFalse(PinHasher.verify("1", "nonsense"))
        assertFalse(PinHasher.verify("1", "5:@@:@@"))
        assertEquals(false, PinHasher.verify("1", ""))
    }
}
