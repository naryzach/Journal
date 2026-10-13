package com.ryang.journal.data.db

import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.PrimaryKey

/** A notebook: entries belong to exactly one journal (Personal, Work, Dreams ...). */
@Entity(tableName = "journals")
data class JournalEntity(
    @PrimaryKey val id: String,
    val name: String,
    /** ARGB colour used for the journal's chip and calendar dots. */
    val color: Int,
    val sortOrder: Int,
    val createdAt: Long,
)

@Entity(
    tableName = "entries",
    foreignKeys = [ForeignKey(JournalEntity::class, parentColumns = ["id"], childColumns = ["journalId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("journalId"), Index("createdAt"), Index("dayEpoch"), Index("deletedAt")],
)
data class EntryEntity(
    @PrimaryKey val id: String,
    val journalId: String,
    val title: String,
    /** Markdown. */
    val body: String,
    /** When the entry is "from": the person can back-date it. Epoch millis. */
    val createdAt: Long,
    val zoneId: String,
    /** createdAt as a local date in [zoneId] (epoch day) and hour of day: what calendars and statistics group by. */
    val dayEpoch: Long,
    val hour: Int,
    val updatedAt: Long,
    /** 0 = not set, 1 (awful) .. 5 (great). */
    val mood: Int,
    val starred: Boolean,
    val wordCount: Int,
    val placeName: String,
    val latitude: Double?,
    val longitude: Double?,
    val weather: String,
    /** Set while the entry is in the trash (epoch millis). */
    val deletedAt: Long?,
)

@Entity(
    tableName = "entry_tags",
    primaryKeys = ["entryId", "tag"],
    foreignKeys = [ForeignKey(EntryEntity::class, parentColumns = ["id"], childColumns = ["entryId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("tag")],
)
data class EntryTagEntity(val entryId: String, val tag: String)

object AttachmentKind {
    const val PHOTO = 0
    const val AUDIO = 1
}

@Entity(
    tableName = "attachments",
    foreignKeys = [ForeignKey(EntryEntity::class, parentColumns = ["id"], childColumns = ["entryId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("entryId")],
)
data class AttachmentEntity(
    @PrimaryKey val id: String,
    val entryId: String,
    val kind: Int,
    /** Name of the file inside the app's media folder. */
    val fileName: String,
    val mime: String,
    val sizeBytes: Long,
    val durationMs: Long,
    val width: Int,
    val height: Int,
    val caption: String,
    val sortOrder: Int,
    val createdAt: Long,
)

@Entity(tableName = "templates")
data class TemplateEntity(
    @PrimaryKey val id: String,
    val name: String,
    val title: String,
    val body: String,
    /** Comma-separated tag names. */
    val tags: String,
    val sortOrder: Int,
)

// ---- query result shapes (not tables) --------------------------------------------------------------------

/** One row of the timeline: everything the list shows, without loading whole entry bodies. */
data class EntryRow(
    val id: String,
    val journalId: String,
    val title: String,
    val preview: String,
    val createdAt: Long,
    val zoneId: String,
    val dayEpoch: Long,
    val mood: Int,
    val starred: Boolean,
    val wordCount: Int,
    val placeName: String,
    val photoCount: Int,
    val audioCount: Int,
    val tagsCsv: String?,
    val firstPhoto: String?,
    val deletedAt: Long?,
)

data class TagCount(val tag: String, val count: Int)

data class MediaTotals(val count: Int, val bytes: Long)
