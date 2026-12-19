package com.naryzach.journal.data.io

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * The Journal backup format: a zip holding
 *   manifest.json, journals.json, templates.json, settings.json,
 *   media/<file>   (photos and voice notes, when included),
 *   entries.jsonl  (one entry per line, so a big journal is never held in memory at once).
 * Every field has a default so newer and older versions of the app can read each other's files.
 */
object Archive {
    const val FORMAT = 1
    const val MANIFEST = "manifest.json"
    const val JOURNALS = "journals.json"
    const val TEMPLATES = "templates.json"
    const val HABITS = "habits.json"
    const val HABIT_RECORDS = "habit_records.json"
    const val SETTINGS = "settings.json"
    const val ENTRIES = "entries.jsonl"
    const val MEDIA_DIR = "media/"

    val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; explicitNulls = false }
}

@Serializable
data class ManifestDto(
    val format: Int = Archive.FORMAT,
    val app: String = "Journal",
    val createdAt: Long = 0,
    val appVersion: String = "",
    val entryCount: Int = 0,
    val mediaCount: Int = 0,
    val includesMedia: Boolean = true,
)

@Serializable
data class JournalDto(val id: String, val name: String, val color: Int = 0, val sortOrder: Int = 0, val createdAt: Long = 0)

@Serializable
data class AttachmentDto(
    val id: String,
    val kind: Int = 0,
    val fileName: String,
    val mime: String = "",
    val sizeBytes: Long = 0,
    val durationMs: Long = 0,
    val width: Int = 0,
    val height: Int = 0,
    val caption: String = "",
    val sortOrder: Int = 0,
    val createdAt: Long = 0,
)

@Serializable
data class EntryDto(
    val id: String,
    val journalId: String,
    val title: String = "",
    val body: String = "",
    val createdAt: Long,
    val zoneId: String = "",
    val updatedAt: Long = 0,
    val mood: Int = 0,
    val starred: Boolean = false,
    val placeName: String = "",
    val latitude: Double? = null,
    val longitude: Double? = null,
    val weather: String = "",
    val deletedAt: Long? = null,
    val tags: List<String> = emptyList(),
    val people: List<String> = emptyList(),
    val attachments: List<AttachmentDto> = emptyList(),
)

@Serializable
data class TemplateDto(val id: String, val name: String, val title: String = "", val body: String = "", val tags: String = "", val sortOrder: Int = 0)

@Serializable
data class HabitDto(
    val id: String,
    val name: String,
    val description: String = "",
    val color: Int = 0,
    val icon: String = "✓",
    val type: Int = 0,
    val targetValue: Double = 1.0,
    val unit: String = "",
    val frequencyType: Int = 0,
    val daysOfWeek: Int = 127,
    val targetDaysPerWeek: Int = 7,
    val reminderTime: String? = null,
    val archived: Boolean = false,
    val sortOrder: Int = 0,
    val createdAt: Long = 0,
    val journalLinked: Boolean = false,
)

@Serializable
data class HabitRecordDto(
    val habitId: String,
    val dayEpoch: Long,
    val value: Double = 1.0,
    val completed: Boolean = true,
    val notes: String = "",
    val updatedAt: Long = 0,
)

enum class ImportMode { MERGE, REPLACE }


class ImportException(message: String) : Exception(message)

data class ImportReport(
    val added: Int = 0,
    val updated: Int = 0,
    val skipped: Int = 0,
    val media: Int = 0,
    val warnings: List<String> = emptyList(),
    val templates: Int = 0,
    val habits: Int = 0,
    val habitRecords: Int = 0,
) {
    val summary: String
        get() {
            val changes = buildList {
                if (added > 0) add("$added new ${if (added == 1) "entry" else "entries"}")
                if (updated > 0) add("$updated updated")
                if (templates > 0) add("$templates ${if (templates == 1) "template" else "templates"}")
                if (habits > 0) add("$habits ${if (habits == 1) "habit" else "habits"}")
                if (habitRecords > 0) add("$habitRecords check-${if (habitRecords == 1) "off" else "offs"}")
            }
            var text = when {
                changes.isNotEmpty() -> changes.joinToString(", ")
                skipped > 0 -> "Nothing new, everything in it was already here"
                else -> "Nothing to import"
            }
            if (changes.isNotEmpty()) {
                if (media > 0) text += ", ${if (media == 1) "1 photo or voice note" else "$media photos and voice notes"}"
                if (skipped > 0) text += " ($skipped already here)"
            }
            return "$text."
        }

    operator fun plus(o: ImportReport) = ImportReport(
        added + o.added,
        updated + o.updated,
        skipped + o.skipped,
        media + o.media,
        warnings + o.warnings,
        templates + o.templates,
        habits + o.habits,
        habitRecords + o.habitRecords,
    )
}
