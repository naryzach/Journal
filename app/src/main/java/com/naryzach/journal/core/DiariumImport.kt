package com.naryzach.journal.core

import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset

enum class DiariumMediaKind { PHOTO, AUDIO, OTHER }

/**
 * Diarium's ".diary" export is a SQLite database: Entries (the id is the entry's date and time as .NET ticks, the text is
 * HTML), Tags (type 0 = a tag, type 1 = a person), EntryTags, Media (the files themselves, as blobs) and Templates.
 * Reading the database needs Android's SQLite, so that part lives in DataManager; the rules for what the data means live here.
 */
object DiariumImport {
    private val magic = "SQLite format 3\u0000".toByteArray(Charsets.US_ASCII)

    fun isSqlite(head: ByteArray): Boolean = head.size >= magic.size && magic.indices.all { head[it] == magic[it] }

    /** .NET ticks (100 ns) between 0001-01-01 and 1970-01-01. */
    private const val TICKS_AT_UNIX_EPOCH = 621_355_968_000_000_000L

    /** The entry's date and time as the wall clock showed it; Diarium stores no time zone. */
    fun localDateTime(ticks: Long): LocalDateTime {
        val since = ticks - TICKS_AT_UNIX_EPOCH
        return LocalDateTime.ofEpochSecond(Math.floorDiv(since, 10_000_000L), (Math.floorMod(since, 10_000_000L) * 100).toInt(), ZoneOffset.UTC)
    }

    fun createdAt(ticks: Long, zone: ZoneId): Long = localDateTime(ticks).atZone(zone).toInstant().toEpochMilli()

    /** Stable, so importing the same file again skips what is already here. */
    fun entryId(ticks: Long) = "diarium-$ticks"

    fun templateId(id: Long) = "diarium-template-$id"

    fun mediaKind(fileEnding: String): DiariumMediaKind = when (fileEnding.trim().removePrefix(".").lowercase()) {
        "jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp" -> DiariumMediaKind.PHOTO
        "m4a", "mp3", "wav", "aac", "ogg", "opus", "amr", "3gp", "flac", "wma" -> DiariumMediaKind.AUDIO
        else -> DiariumMediaKind.OTHER
    }

    /** A 1-5 rating becomes the mood; anything else means "not set". */
    fun mood(rating: Int): Int = if (rating in 1..5) rating else 0

    /** (0, 0) is how the file says "no location". */
    fun hasLocation(lat: Double, lon: Double) = (lat != 0.0 || lon != 0.0) && lat in -90.0..90.0 && lon in -180.0..180.0

    fun body(html: String): String = HtmlToMarkdown.convert(html)

    fun tag(value: String): String = TagNames.normalize(HtmlToMarkdown.decodeEntities(value))
}
