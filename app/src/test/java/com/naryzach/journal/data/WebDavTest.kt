package com.naryzach.journal.data

import com.naryzach.journal.data.backup.BackupException
import com.naryzach.journal.data.backup.BackupNames
import com.naryzach.journal.data.backup.WebDavBackupDestination
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import java.io.File
import java.time.LocalDateTime

class WebDavTest {
    private lateinit var server: MockWebServer

    @Before fun start() { server = MockWebServer().also { it.start() } }
    @After fun stop() { server.shutdown() }

    private fun dest(folder: String = "Journal/Backups") =
        WebDavBackupDestination(server.url("/remote.php/dav/files/me/").toString(), "me", "pw", folder)

    private val listing = """<?xml version="1.0"?>
        <d:multistatus xmlns:d="DAV:">
          <d:response><d:href>/remote.php/dav/files/me/Journal/Backups/</d:href>
            <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
          <d:response><d:href>/remote.php/dav/files/me/Journal/Backups/journal-backup-20261012-081500.zip</d:href>
            <d:propstat><d:prop><d:getcontentlength>2048</d:getcontentlength><d:getlastmodified>Mon, 12 Oct 2026 15:15:00 GMT</d:getlastmodified><d:resourcetype/></d:prop></d:propstat></d:response>
          <d:response><d:href>/remote.php/dav/files/me/Journal/Backups/journal-backup-20261013-090000.zip.enc</d:href>
            <d:propstat><d:prop><d:getcontentlength>4096</d:getcontentlength><d:resourcetype/></d:prop></d:propstat></d:response>
          <d:response><d:href>/remote.php/dav/files/me/Journal/Backups/notes.txt</d:href>
            <d:propstat><d:prop><d:getcontentlength>5</d:getcontentlength><d:resourcetype/></d:prop></d:propstat></d:response>
        </d:multistatus>""".trimIndent()

    @Test fun lists_only_journal_backups_with_sizes_and_dates() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(207).setBody(listing))
        val found = dest().list()
        assertEquals(listOf("journal-backup-20261012-081500.zip", "journal-backup-20261013-090000.zip.enc"), found.map { it.name })
        assertEquals(2048L, found[0].sizeBytes)
        assertTrue(found[0].modifiedAt > 0)
        assertTrue(found[1].isEncrypted)
        val req = server.takeRequest()
        assertEquals("PROPFIND", req.method)
        assertEquals("1", req.getHeader("Depth"))
        assertEquals("/remote.php/dav/files/me/Journal/Backups/", req.path)
        assertTrue(req.getHeader("Authorization")!!.startsWith("Basic "))
    }

    @Test fun a_missing_folder_is_an_empty_list() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(404))
        assertTrue(dest().list().isEmpty())
    }

    private fun backupFile(size: Int = 1000) = File.createTempFile("backup", ".zip").apply { writeBytes(ByteArray(size) { it.toByte() }); deleteOnExit() }

    @Test fun upload_creates_each_folder_level_then_sends_the_file_and_names_it() = runBlocking {
        repeat(2) { server.enqueue(MockResponse().setResponseCode(201)) } // MKCOL x2
        server.enqueue(MockResponse().setResponseCode(201)) // PUT
        server.enqueue(MockResponse().setResponseCode(201)) // MOVE
        dest().upload("journal-backup-20261012-081500.zip", backupFile())
        assertEquals(4, server.requestCount)
        val r1 = server.takeRequest(); val r2 = server.takeRequest(); val put = server.takeRequest(); val move = server.takeRequest()
        assertEquals("MKCOL", r1.method); assertEquals("/remote.php/dav/files/me/Journal/", r1.path)
        assertEquals("MKCOL", r2.method); assertEquals("/remote.php/dav/files/me/Journal/Backups/", r2.path)
        assertEquals("PUT", put.method)
        assertEquals("/remote.php/dav/files/me/Journal/Backups/.journal-backup-20261012-081500.zip.tmp", put.path)
        assertEquals(1000L, put.bodySize)
        assertEquals("application/zip", put.getHeader("Content-Type"))
        assertEquals("MOVE", move.method); assertEquals(put.path, move.path)
        assertEquals(server.url("/remote.php/dav/files/me/Journal/Backups/journal-backup-20261012-081500.zip").toString(), move.getHeader("Destination"))
    }

    @Test fun an_upload_that_breaks_off_never_gets_the_name_of_a_backup() {
        server.dispatcher = object : Dispatcher() {
            override fun peek() = MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_DURING_REQUEST_BODY) // the connection goes halfway through a file
            override fun dispatch(request: RecordedRequest) = MockResponse().setResponseCode(201)
        }
        try {
            runBlocking { dest("Journal").upload("journal-backup-20261012-081500.zip", backupFile(3_000_000)) }
            fail()
        } catch (e: BackupException) {
            assertEquals(BackupException.Kind.NETWORK, e.kind)
        }
        val seen = List(server.requestCount) { server.takeRequest() }
        assertTrue(seen.any { it.method == "PUT" && it.bodySize < 3_000_000 })
        assertTrue(seen.filter { it.method == "PUT" }.all { it.path!!.endsWith("/.journal-backup-20261012-081500.zip.tmp") })
        assertFalse(seen.any { it.method == "MOVE" })
    }

    @Test fun a_server_that_cannot_rename_gets_the_file_under_its_own_name() = runBlocking {
        for (code in listOf(405, 201, 502, 204, 201)) server.enqueue(MockResponse().setResponseCode(code)) // MKCOL, PUT, MOVE, DELETE, PUT
        dest("Journal").upload("journal-backup-20261012-081500.zip", backupFile())
        assertEquals(5, server.requestCount)
        val seen = List(5) { server.takeRequest() }
        assertEquals(listOf("MKCOL", "PUT", "MOVE", "DELETE", "PUT"), seen.map { it.method })
        assertEquals(seen[1].path, seen[3].path)
        assertEquals("/remote.php/dav/files/me/Journal/journal-backup-20261012-081500.zip", seen[4].path)
        assertEquals(1000L, seen[4].bodySize)
    }

    /** Nextcloud answers 400 to names that end in .part. */
    @Test fun a_server_that_refuses_the_temporary_name_gets_the_file_under_its_own_name() = runBlocking {
        assertFalse(BackupNames.unfinished("journal-backup-20261012-081500.zip").endsWith("part"))
        for (code in listOf(405, 400, 404, 201)) server.enqueue(MockResponse().setResponseCode(code)) // MKCOL, PUT, DELETE, PUT
        dest("Journal").upload("journal-backup-20261012-081500.zip", backupFile())
        val seen = List(server.requestCount) { server.takeRequest() }
        assertEquals(listOf("MKCOL", "PUT", "DELETE", "PUT"), seen.map { it.method })
        assertEquals("/remote.php/dav/files/me/Journal/journal-backup-20261012-081500.zip", seen[3].path)
        assertEquals(1000L, seen[3].bodySize)
    }

    @Test fun a_server_that_is_full_never_sees_the_name_of_a_backup() {
        for (code in listOf(405, 507)) server.enqueue(MockResponse().setResponseCode(code)) // MKCOL, PUT
        try {
            runBlocking { dest("Journal").upload("journal-backup-20261012-081500.zip", backupFile()) }
            fail()
        } catch (e: BackupException) {
            assertTrue(e.message!!.contains("space"))
        }
        assertEquals(2, server.requestCount)
    }

    @Test fun what_a_broken_upload_left_behind_is_not_listed_and_gets_cleared_away() = runBlocking {
        val left = listOf(".journal-backup-20261014-070000.zip.tmp", ".journal-backup-20261013-070000.zip.part") // the second as 1.1.4 called them
        val all = listing.replace("notes.txt", left[0]).replace("</d:multistatus>", listOf("notes.txt", left[1], ".skilog-backup-20261014-070000.zip.tmp").joinToString("") {
            "<d:response><d:href>/remote.php/dav/files/me/Journal/Backups/$it</d:href><d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat></d:response>"
        } + "</d:multistatus>")
        repeat(2) { server.enqueue(MockResponse().setResponseCode(207).setBody(all)) }
        repeat(2) { server.enqueue(MockResponse().setResponseCode(204)) } // DELETE
        assertEquals(listOf("journal-backup-20261012-081500.zip", "journal-backup-20261013-090000.zip.enc"), dest().list().map { it.name })
        dest().removeUnfinished()
        assertEquals(4, server.requestCount)
        repeat(2) { assertEquals("PROPFIND", server.takeRequest().method) }
        val gone = List(2) { server.takeRequest() }
        assertEquals(listOf("DELETE", "DELETE"), gone.map { it.method })
        assertEquals(left.map { "/remote.php/dav/files/me/Journal/Backups/$it" }, gone.map { it.path })
    }

    @Test fun an_existing_folder_is_not_an_error() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(405)) // MKCOL: already exists
        server.enqueue(MockResponse().setResponseCode(204)) // PUT overwrote
        server.enqueue(MockResponse().setResponseCode(204)) // MOVE overwrote
        dest("Journal").upload("journal-backup-1.zip", backupFile(1))
        assertEquals(3, server.requestCount)
    }

    @Test fun wrong_password_is_explained() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(401))
        try {
            dest().test()
            fail()
        } catch (e: BackupException) {
            assertEquals(BackupException.Kind.AUTH, e.kind)
            assertTrue(e.message!!.contains("username or password"))
        }
    }

    @Test fun test_connection_writes_and_removes_a_probe_file() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(207).setBody("<d:multistatus xmlns:d=\"DAV:\"/>")) // PROPFIND root
        repeat(2) { server.enqueue(MockResponse().setResponseCode(201)) } // MKCOL
        server.enqueue(MockResponse().setResponseCode(201)) // PUT probe
        server.enqueue(MockResponse().setResponseCode(204)) // DELETE probe
        val msg = dest().test()
        assertTrue(msg.contains("can write"))
        val methods = (1..5).map { server.takeRequest().method }
        assertEquals(listOf("PROPFIND", "MKCOL", "MKCOL", "PUT", "DELETE"), methods)
    }

    @Test fun download_and_delete() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(200).setBody("zipbytes"))
        server.enqueue(MockResponse().setResponseCode(204))
        val d = dest()
        val target = File.createTempFile("download", ".zip").apply { deleteOnExit() }
        val b = com.naryzach.journal.data.backup.RemoteBackup("journal-backup-1.zip", 8, 0, "journal-backup-1.zip")
        d.download(b, target)
        assertEquals("zipbytes", target.readText())
        d.delete(b)
        assertEquals("GET", server.takeRequest().method)
        assertEquals("DELETE", server.takeRequest().method)
    }

    @Test fun bad_addresses_are_rejected() {
        try {
            WebDavBackupDestination.normalize("http://")
            fail()
        } catch (e: BackupException) {
        }
        assertEquals("https://nas.local/dav", WebDavBackupDestination.normalize("nas.local/dav/").toString())
    }
}

class BackupNamesTest {
    @Test fun names_sort_by_time_and_say_if_encrypted() {
        val t = LocalDateTime.of(2026, 10, 12, 8, 15, 0)
        val plain = BackupNames.forTimestamp(t, encrypted = false)
        val enc = BackupNames.forTimestamp(t.plusDays(1), encrypted = true)
        assertEquals("journal-backup-20261012-081500.zip", plain)
        assertEquals("journal-backup-20261013-081500.zip.enc", enc)
        assertTrue(plain < enc)
        assertTrue(BackupNames.isBackup(plain) && BackupNames.isBackup(enc))
        assertFalse(BackupNames.isBackup("skilog-backup-20261012-081500.zip"))
        assertFalse(BackupNames.isBackup("journal-backup-x.txt"))
        assertTrue(BackupNames.isEncrypted(enc))
        for (name in listOf(plain, enc)) {
            assertTrue(BackupNames.isUnfinished(BackupNames.unfinished(name)))
            assertFalse(BackupNames.isBackup(BackupNames.unfinished(name)))
            assertFalse(BackupNames.isUnfinished(name))
        }
        assertEquals("Oct 12, 2026  8:15 AM", BackupNames.label(plain))
    }
}

class ImportReportTest {
    @Test fun describes_what_happened() {
        assertEquals("112 new entries, 6 photos and voice notes.", com.naryzach.journal.data.io.ImportReport(added = 112, media = 6).summary)
        assertEquals("1 new entry.", com.naryzach.journal.data.io.ImportReport(added = 1).summary)
        assertEquals("2 new entries, 3 updated (5 already here).", com.naryzach.journal.data.io.ImportReport(added = 2, updated = 3, skipped = 5).summary)
        assertEquals("Nothing new, everything in it was already here.", com.naryzach.journal.data.io.ImportReport(skipped = 113, media = 6).summary)
        assertEquals("Nothing to import.", com.naryzach.journal.data.io.ImportReport().summary)
        val total = com.naryzach.journal.data.io.ImportReport(added = 1) + com.naryzach.journal.data.io.ImportReport(added = 2, skipped = 1)
        assertEquals("3 new entries (1 already here).", total.summary)
    }
}
