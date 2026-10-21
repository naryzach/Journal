package com.naryzach.journal.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

/** An entry in the shape the exporters (Markdown, text, PDF) want: names instead of ids, nothing database-specific. */
data class ExportEntry(
    val id: String,
    val title: String,
    val body: String,
    val createdAt: Long,
    val zoneId: String,
    val journal: String,
    val tags: List<String>,
    val mood: Int,
    val starred: Boolean,
    val place: String,
    val weather: String,
    /** Photos and voice notes: stored file name inside the app, and the name to use in an export. */
    val photos: List<ExportMedia> = emptyList(),
    val audio: List<ExportMedia> = emptyList(),
) {
    val zone: ZoneId get() = runCatching { ZoneId.of(zoneId) }.getOrDefault(ZoneId.systemDefault())
    val dateTime: ZonedDateTime get() = Instant.ofEpochMilli(createdAt).atZone(zone)
}

data class ExportMedia(val storedName: String, val exportName: String, val caption: String = "")

val MOOD_NAMES = listOf("", "Awful", "Bad", "Okay", "Good", "Great")

object MarkdownExport {
    private val stamp = DateTimeFormatter.ofPattern("yyyy-MM-dd-HHmm")

    /** File names are safe on every file system and sort by date. */
    fun fileName(e: ExportEntry): String {
        val slug = (e.title.ifBlank { Md.firstLine(e.body) }).lowercase()
            .replace(Regex("[^\\p{L}\\p{N}]+"), "-").trim('-').take(40)
        return e.dateTime.format(stamp) + (if (slug.isNotEmpty()) "-$slug" else "") + ".md"
    }

    private fun yaml(s: String) = "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ") + "\""

    /** The entry as Markdown with a small YAML header, photos linked from an `attachments/` folder. */
    fun render(e: ExportEntry, withMedia: Boolean = true): String = buildString {
        append("---\n")
        append("title: ").append(yaml(e.title)).append('\n')
        append("date: ").append(e.dateTime.format(DateTimeFormatter.ISO_OFFSET_DATE_TIME)).append('\n')
        append("timezone: ").append(e.zoneId).append('\n')
        append("journal: ").append(yaml(e.journal)).append('\n')
        if (e.tags.isNotEmpty()) append("tags: [").append(e.tags.joinToString(", ")).append("]\n")
        if (e.mood in 1..5) append("mood: ").append(e.mood).append('\n')
        if (e.starred) append("starred: true\n")
        if (e.place.isNotBlank()) append("place: ").append(yaml(e.place)).append('\n')
        if (e.weather.isNotBlank()) append("weather: ").append(yaml(e.weather)).append('\n')
        append("id: ").append(e.id).append('\n')
        append("---\n\n")
        if (e.title.isNotBlank()) append("# ").append(e.title).append("\n\n")
        append(e.body.trimEnd())
        if (withMedia) {
            if (e.photos.isNotEmpty()) append("\n\n").append(e.photos.joinToString("\n") { "![${it.caption}](attachments/${it.exportName})" })
            if (e.audio.isNotEmpty()) append("\n\n").append(e.audio.joinToString("\n") { "[Voice note](attachments/${it.exportName})" })
        }
        append('\n')
    }
}

object TextExport {
    private val header = DateTimeFormatter.ofPattern("EEEE, MMMM d, yyyy 'at' h:mm a")

    /** Plain text with no Markdown marks: for sharing one entry or writing a whole journal into one .txt file. */
    fun render(e: ExportEntry): String = buildString {
        append(e.dateTime.format(header))
        if (e.place.isNotBlank()) append("  ·  ").append(e.place)
        append('\n')
        if (e.title.isNotBlank()) append(e.title).append('\n')
        append('\n').append(Md.plain(e.body))
        val extras = ArrayList<String>()
        if (e.tags.isNotEmpty()) extras.add(e.tags.joinToString(" ") { "#$it" })
        if (e.mood in 1..5) extras.add("Mood: ${MOOD_NAMES[e.mood]}")
        if (e.weather.isNotBlank()) extras.add(e.weather)
        if (extras.isNotEmpty()) append("\n\n").append(extras.joinToString("  ·  "))
        append('\n')
    }

    fun renderAll(entries: List<ExportEntry>): String = entries.joinToString("\n" + "—".repeat(24) + "\n\n") { render(it) }
}

/** A note read from a Markdown or text file. */
data class ParsedNote(
    val title: String,
    val body: String,
    val createdAt: Long?,
    val zoneId: String?,
    val tags: List<String>,
    val mood: Int,
    val starred: Boolean,
    val journal: String?,
    val place: String,
    val weather: String,
    val id: String?,
)

object NoteImport {
    private val dateInName = Regex("^(\\d{4})-(\\d{2})-(\\d{2})(?:[-_ T](\\d{2})[:.-]?(\\d{2}))?")

    private fun unquote(v: String): String {
        val t = v.trim()
        return if (t.length >= 2 && ((t.first() == '"' && t.last() == '"') || (t.first() == '\'' && t.last() == '\''))) {
            t.substring(1, t.length - 1).replace("\\\"", "\"").replace("\\\\", "\\")
        } else t
    }

    private fun parseList(v: String, following: List<String>): List<String> {
        val t = v.trim()
        if (t.startsWith("[") && t.endsWith("]")) return t.substring(1, t.length - 1).split(',').map { unquote(it) }
        if (t.isEmpty()) return following.takeWhile { it.trimStart().startsWith("-") }.map { unquote(it.trim().removePrefix("-").trim()) }
        return t.split(',').map { unquote(it) }
    }

    private fun parseInstant(raw: String, zone: ZoneId?): Pair<Long, String?>? {
        val t = raw.trim()
        runCatching { OffsetDateTime.parse(t) }.getOrNull()?.let { return it.toInstant().toEpochMilli() to null }
        runCatching { ZonedDateTime.parse(t) }.getOrNull()?.let { return it.toInstant().toEpochMilli() to it.zone.id }
        runCatching { LocalDateTime.parse(t.replace(' ', 'T')) }.getOrNull()?.let { return it.atZone(zone ?: ZoneId.systemDefault()).toInstant().toEpochMilli() to null }
        runCatching { LocalDate.parse(t) }.getOrNull()?.let { return it.atTime(12, 0).atZone(zone ?: ZoneId.systemDefault()).toInstant().toEpochMilli() to null }
        return null
    }

    /** A date in the first part of a file name such as `2024-03-09-0815-a-good-day.md`. */
    fun dateFromFileName(name: String, zone: ZoneId = ZoneId.systemDefault()): Long? {
        val m = dateInName.find(name.substringAfterLast('/')) ?: return null
        return runCatching {
            LocalDateTime.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt(),
                m.groupValues[4].ifEmpty { "12" }.toInt(), m.groupValues[5].ifEmpty { "0" }.toInt()).atZone(zone).toInstant().toEpochMilli()
        }.getOrNull()
    }

    /**
     * Reads a note: YAML front matter (title, date, tags, mood, journal, starred, place, weather, id) when there is one,
     * else a leading "# Title" line, else the file name. [lastModified] is the fallback date.
     */
    fun parse(fileName: String, text: String, lastModified: Long, zone: ZoneId = ZoneId.systemDefault()): ParsedNote {
        val normalized = text.replace("\r\n", "\n").replace('\r', '\n').removePrefix("\uFEFF")
        var meta = emptyMap<String, String>()
        var tags = emptyList<String>()
        var body = normalized
        if (normalized.startsWith("---\n")) {
            val end = normalized.indexOf("\n---", 4)
            if (end > 0) {
                val lines = normalized.substring(4, end).split('\n')
                val map = LinkedHashMap<String, String>()
                lines.forEachIndexed { i, line ->
                    val idx = line.indexOf(':')
                    if (idx > 0 && !line.startsWith(" ") && !line.startsWith("-")) {
                        val key = line.substring(0, idx).trim().lowercase()
                        val value = line.substring(idx + 1)
                        map[key] = value
                        if (key == "tags" || key == "tag" || key == "keywords") tags = parseList(value, lines.drop(i + 1))
                    }
                }
                meta = map
                body = normalized.substring(end + 4).removePrefix("\n").trimStart('\n')
            }
        }
        var title = meta["title"]?.let(::unquote).orEmpty()
        if (title.isEmpty()) {
            val first = body.lineSequence().firstOrNull { it.isNotBlank() }
            if (first != null && first.startsWith("# ")) {
                title = first.removePrefix("# ").trim()
                body = body.substring(body.indexOf(first) + first.length).trimStart('\n')
            }
        } else {
            // our own export repeats the title as a heading under the front matter
            val first = body.lineSequence().firstOrNull { it.isNotBlank() }
            if (first != null && first.trim() == "# $title") body = body.substring(body.indexOf(first) + first.length).trimStart('\n')
        }
        if (title.isEmpty() && dateFromFileName(fileName, zone) == null) {
            title = fileName.substringAfterLast('/').substringBeforeLast('.').replace('_', ' ').replace('-', ' ').trim()
        }
        val tzName = meta["timezone"]?.let(::unquote)?.takeIf { runCatching { ZoneId.of(it) }.isSuccess }
        val dateRaw = meta["date"] ?: meta["created"] ?: meta["createdat"] ?: meta["created_at"]
        val parsed = dateRaw?.let { parseInstant(unquote(it), tzName?.let(ZoneId::of) ?: zone) }
        val createdAt = parsed?.first ?: dateFromFileName(fileName, zone) ?: lastModified
        return ParsedNote(
            title = title,
            body = body.trimEnd(),
            createdAt = createdAt,
            zoneId = tzName ?: parsed?.second,
            tags = tags.map(TagNames::normalize).filter { it.isNotEmpty() }.distinct(),
            mood = meta["mood"]?.trim()?.toIntOrNull()?.coerceIn(0, 5) ?: 0,
            starred = meta["starred"]?.trim()?.equals("true", true) == true || meta["favorite"]?.trim()?.equals("true", true) == true,
            journal = meta["journal"]?.let(::unquote)?.takeIf { it.isNotBlank() },
            place = meta["place"]?.let(::unquote).orEmpty(),
            weather = meta["weather"]?.let(::unquote).orEmpty(),
            id = meta["id"]?.trim()?.takeIf { it.isNotEmpty() },
        )
    }

    /** Relative image / audio links in a body, so the importer can pull the files in as attachments. */
    data class MediaRef(val fullMatch: String, val path: String, val isImage: Boolean)

    private val mediaLink = Regex("(!?)\\[[^\\]]*]\\(([^)\\s]+)\\)")

    fun mediaRefs(body: String): List<MediaRef> =
        mediaLink.findAll(body).mapNotNull { m ->
            val path = m.groupValues[2]
            if (path.contains("://") || path.startsWith("#") || path.startsWith("mailto:")) return@mapNotNull null
            val isImage = m.groupValues[1] == "!"
            val ext = path.substringAfterLast('.', "").lowercase()
            val media = ext in IMAGE_EXT || ext in AUDIO_EXT
            if (!media) null else MediaRef(m.value, path, isImage || ext in IMAGE_EXT)
        }.toList()

    val IMAGE_EXT = setOf("jpg", "jpeg", "png", "gif", "webp", "heic", "bmp")
    val AUDIO_EXT = setOf("m4a", "mp3", "aac", "wav", "ogg", "opus", "3gp")

    /** A stable id for a file imported without one, so importing the same file twice doesn't duplicate it. */
    fun stableId(prefix: String, vararg parts: Any?): String {
        val md = MessageDigest.getInstance("SHA-1")
        parts.forEach { md.update((it?.toString() ?: "").toByteArray()); md.update(0) }
        return prefix + md.digest().joinToString("") { "%02x".format(it) }.take(32)
    }
}

// ---- Day One ---------------------------------------------------------------------------------------------

data class DayOneMedia(val identifier: String, val md5: String, val extension: String, val durationMs: Long = 0)

data class DayOneEntry(
    val uuid: String,
    val createdAt: Long,
    val modifiedAt: Long,
    val zoneId: String?,
    val title: String,
    val body: String,
    val tags: List<String>,
    val starred: Boolean,
    val place: String,
    val latitude: Double?,
    val longitude: Double?,
    val weather: String,
    val photos: List<DayOneMedia>,
    val audios: List<DayOneMedia>,
)

/** Reads the JSON that Day One's "Export > JSON" produces (also the per-journal files inside its zip). */
object DayOneImport {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }
    private val momentLine = Regex("(?m)^[ \\t]*!?\\[[^\\]]*]\\(dayone-moment:[^)]*\\)[ \\t]*\\n?")
    private val momentInline = Regex("!?\\[[^\\]]*]\\(dayone-moment:[^)]*\\)")

    private fun JsonElement?.obj() = this as? JsonObject
    private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
    private fun JsonElement?.dbl(): Double? = (this as? JsonPrimitive)?.doubleOrNull

    fun looksLikeDayOne(text: String): Boolean {
        val head = text.take(4000)
        return head.contains("\"entries\"") && (head.contains("\"metadata\"") || head.contains("\"creationDate\""))
    }

    fun parse(text: String): List<DayOneEntry> {
        val root = json.parseToJsonElement(text).obj() ?: return emptyList()
        val list = root["entries"] as? JsonArray ?: return emptyList()
        return list.mapNotNull { runCatching { entry(it.obj() ?: return@mapNotNull null) }.getOrNull() }
    }

    private val looseOffset = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss[.SSS]xx")

    private fun parseDate(s: String?): Long? = s?.let {
        runCatching { Instant.parse(it).toEpochMilli() }.getOrNull()
            ?: runCatching { OffsetDateTime.parse(it).toInstant().toEpochMilli() }.getOrNull()
            ?: runCatching { OffsetDateTime.parse(it, looseOffset).toInstant().toEpochMilli() }.getOrNull()
    }

    private fun media(arr: JsonElement?): List<DayOneMedia> =
        (arr as? JsonArray)?.mapNotNull { m ->
            val o = m.obj() ?: return@mapNotNull null
            val id = o["identifier"].str() ?: return@mapNotNull null
            val md5 = o["md5"].str() ?: return@mapNotNull null
            val ext = (o["type"].str() ?: o["format"].str() ?: "").lowercase().removePrefix(".")
            DayOneMedia(id, md5, ext, ((o["duration"] as? JsonPrimitive)?.doubleOrNull?.times(1000))?.toLong() ?: 0L)
        }.orEmpty()

    private fun entry(o: JsonObject): DayOneEntry {
        val uuid = o["uuid"].str() ?: throw IllegalArgumentException("no uuid")
        val created = parseDate(o["creationDate"].str()) ?: throw IllegalArgumentException("no date")
        val modified = parseDate(o["modifiedDate"].str()) ?: created
        var text = o["text"].str().orEmpty().replace("\\.", ".").replace("\\!", "!").replace("\\-", "-").replace("\\(", "(").replace("\\)", ")")
            .replace("\\#", "#").replace("\\*", "*").replace("\\_", "_").replace("\\[", "[").replace("\\]", "]")
        text = momentLine.replace(text, "")
        text = momentInline.replace(text, "").trim('\n', ' ')
        var title = ""
        val firstLine = text.lineSequence().firstOrNull { it.isNotBlank() }
        if (firstLine != null && firstLine.startsWith("# ")) {
            title = firstLine.removePrefix("# ").trim()
            text = text.substring(text.indexOf(firstLine) + firstLine.length).trimStart('\n')
        }
        val loc = o["location"].obj()
        val weatherObj = o["weather"].obj()
        val weather = weatherObj?.let { w ->
            val cond = w["conditionsDescription"].str().orEmpty()
            val t = w["temperatureCelsius"].dbl()
            listOfNotNull(cond.takeIf { it.isNotBlank() }, t?.let { "${Math.round(it)}°C" }).joinToString(", ")
        }.orEmpty()
        val place = listOfNotNull(loc?.get("placeName").str(), loc?.get("localityName").str()).filter { it.isNotBlank() }.distinct().joinToString(", ")
        return DayOneEntry(
            uuid = uuid.lowercase(), createdAt = created, modifiedAt = modified,
            zoneId = o["timeZone"].str()?.takeIf { runCatching { ZoneId.of(it) }.isSuccess },
            title = title, body = text,
            tags = (o["tags"] as? JsonArray)?.mapNotNull { it.str() }?.map(TagNames::normalize)?.filter { it.isNotEmpty() }?.distinct().orEmpty(),
            starred = (o["starred"] as? JsonPrimitive)?.booleanOrNull == true,
            place = place, latitude = loc?.get("latitude").dbl(), longitude = loc?.get("longitude").dbl(),
            weather = weather, photos = media(o["photos"]), audios = media(o["audios"]),
        )
    }
}

internal fun JsonElement.asLong(): Long? = (this as? JsonPrimitive)?.longOrNull
internal val ZoneOffsetUtc: ZoneOffset = ZoneOffset.UTC
