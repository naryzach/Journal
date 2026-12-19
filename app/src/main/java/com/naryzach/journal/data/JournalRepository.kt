package com.naryzach.journal.data

import androidx.room.withTransaction
import com.naryzach.journal.core.EntryStat
import com.naryzach.journal.core.EntryTemplate
import com.naryzach.journal.core.Md
import com.naryzach.journal.core.TagNames
import com.naryzach.journal.core.Templates
import com.naryzach.journal.data.db.AppDatabase
import com.naryzach.journal.data.db.AttachmentEntity
import com.naryzach.journal.data.db.EntryEntity
import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.EntryQueries
import com.naryzach.journal.data.db.EntryRow
import com.naryzach.journal.data.db.EntryPersonEntity
import com.naryzach.journal.data.db.EntryTagEntity
import com.naryzach.journal.data.db.PersonCount
import com.naryzach.journal.data.db.JournalCount
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.data.db.MediaTotals
import com.naryzach.journal.data.db.TagCount
import com.naryzach.journal.data.db.TemplateEntity
import com.naryzach.journal.data.media.MediaFiles
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

/** An entry as the editor holds it: the row plus its tags and attachments. */
data class EntryDraft(
    val id: String,
    val journalId: String,
    val title: String,
    val body: String,
    val createdAt: Long,
    val zoneId: String,
    val mood: Int,
    val starred: Boolean,
    val placeName: String,
    val latitude: Double?,
    val longitude: Double?,
    val weather: String,
    val tags: List<String>,
    val people: List<String> = emptyList(),
    val attachments: List<AttachmentEntity>,
    val deletedAt: Long? = null,
    /** When it was last saved; 0 for a draft that has never been saved. */
    val updatedAt: Long = 0,
) {
    /** True when there is nothing worth saving yet. */
    val isBlank: Boolean
        get() = title.isBlank() && body.isBlank() && attachments.isEmpty() && tags.isEmpty() && people.isEmpty() && mood == 0 && placeName.isBlank()

    val date: LocalDate get() = Instant.ofEpochMilli(createdAt).atZone(zone()).toLocalDate()

    fun zone(): ZoneId = runCatching { ZoneId.of(zoneId) }.getOrDefault(ZoneId.systemDefault())

    companion object {
        fun blank(journalId: String, at: Long = System.currentTimeMillis(), zone: ZoneId = ZoneId.systemDefault()) = EntryDraft(
            id = UUID.randomUUID().toString(), journalId = journalId, title = "", body = "", createdAt = at, zoneId = zone.id,
            mood = 0, starred = false, placeName = "", latitude = null, longitude = null, weather = "", tags = emptyList(), people = emptyList(), attachments = emptyList(),
        )
    }
}

/** One line of the timeline. */
data class EntryItem(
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
    val tags: List<String>,
    val people: List<String> = emptyList(),
    val firstPhoto: String?,
    val deletedAt: Long?,
) {
    val date: LocalDate get() = LocalDate.ofEpochDay(dayEpoch)
}

fun EntryRow.toItem() = EntryItem(
    id = id, journalId = journalId, title = title, preview = Md.preview(preview, 260), createdAt = createdAt, zoneId = zoneId,
    dayEpoch = dayEpoch, mood = mood, starred = starred, wordCount = wordCount, placeName = placeName, photoCount = photoCount,
    audioCount = audioCount, tags = tagsCsv?.split(',')?.filter { it.isNotBlank() }?.sorted().orEmpty(), people = peopleCsv?.split(',')?.filter { it.isNotBlank() }?.sorted().orEmpty(), firstPhoto = firstPhoto, deletedAt = deletedAt,
)

class JournalRepository(private val db: AppDatabase, val media: MediaFiles) {
    private val entries = db.entryDao()
    private val journalsDao = db.journalDao()
    private val tagsDao = db.tagDao()
    private val attachments = db.attachmentDao()
    private val templatesDao = db.templateDao()
    private val peopleDao = db.personDao()

    /** Called after anything the journal contains changes; the backup scheduler uses it to queue a backup. */
    var onChanged: (() -> Unit)? = null
    private fun changed() { onChanged?.invoke() }

    /** Called with the days (epoch days) whose entries were just written, trashed, restored or removed: journal-linked habits follow them. */
    var onDaysTouched: ((Set<Long>) -> Unit)? = null
    private fun touched(vararg days: Long?) { onDaysTouched?.invoke(days.filterNotNull().toSet()) }

    val journals: Flow<List<JournalEntity>> = journalsDao.observeAll()
    val journalCounts: Flow<List<JournalCount>> = journalsDao.observeCounts()
    val tagCounts: Flow<List<TagCount>> = tagsDao.observeCounts()
    val peopleCounts: Flow<List<PersonCount>> = peopleDao.observeCounts()
    val stats: Flow<List<EntryStat>> = entries.observeStats()
    val entryCount: Flow<Int> = entries.observeCount()
    val trashCount: Flow<Int> = entries.observeTrashCount()
    val mediaTotals: Flow<MediaTotals> = attachments.observeTotals()

    /** Built-in templates followed by the person's own. */
    val templates: Flow<List<EntryTemplate>> = templatesDao.observeAll().map { list ->
        list.map { EntryTemplate(it.id, it.name, it.title, it.body, TagNames.parse(it.tags), builtIn = false) }
    }

    fun entries(filter: EntryFilter): Flow<List<EntryItem>> =
        entries.observeRows(EntryQueries.list(filter)).map { rows -> rows.map { it.toItem() } }

    suspend fun entriesOnce(filter: EntryFilter): List<EntryItem> = entries.rows(EntryQueries.list(filter)).map { it.toItem() }

    fun observeEntry(id: String): Flow<EntryEntity?> = entries.observe(id)

    fun observeDraft(id: String): Flow<EntryDraft?> =
        combine(entries.observe(id), tagsDao.observeOf(id), peopleDao.observeOf(id), attachments.observeOf(id)) { e, t, p, a -> e?.toDraft(t, p, a) }

    suspend fun load(id: String): EntryDraft? {
        val e = entries.get(id) ?: return null
        return e.toDraft(tagsDao.of(id), peopleDao.of(id), attachments.of(id))
    }

    private fun EntryEntity.toDraft(tags: List<String>, people: List<String>, atts: List<AttachmentEntity>) = EntryDraft(
        id = id, journalId = journalId, title = title, body = body, createdAt = createdAt, zoneId = zoneId, mood = mood, starred = starred,
        placeName = placeName, latitude = latitude, longitude = longitude, weather = weather, tags = tags, people = people, attachments = atts, deletedAt = deletedAt, updatedAt = updatedAt,
    )

    // ---- writing -------------------------------------------------------------------------------------------

    /** Inserts or updates an entry together with its tags and attachments, atomically. */
    suspend fun save(d: EntryDraft, now: Long = System.currentTimeMillis()) {
        val zone = d.zone()
        val at = Instant.ofEpochMilli(d.createdAt).atZone(zone)
        val tags = d.tags.map(TagNames::normalize).filter { it.isNotEmpty() }.distinct()
        val people = d.people.map(TagNames::normalize).filter { it.isNotEmpty() }.distinct()
        val previous = attachments.of(d.id)
        val keep = d.attachments.map { it.id }
        val dayBefore = entries.dayOf(d.id) // the entry may have been moved to another date
        db.withTransaction {
            entries.upsert(
                EntryEntity(
                    id = d.id, journalId = d.journalId, title = d.title.trim(), body = d.body, createdAt = d.createdAt, zoneId = zone.id,
                    dayEpoch = at.toLocalDate().toEpochDay(), hour = at.hour, updatedAt = now, mood = d.mood, starred = d.starred,
                    wordCount = Md.wordCount(d.title + "\n" + d.body), placeName = d.placeName, latitude = d.latitude, longitude = d.longitude,
                    weather = d.weather, deletedAt = d.deletedAt,
                )
            )
            tagsDao.clear(d.id)
            tagsDao.insertAll(tags.map { EntryTagEntity(d.id, it) })
            peopleDao.clear(d.id)
            peopleDao.insertAll(people.map { EntryPersonEntity(d.id, it) })
            if (keep.isEmpty()) attachments.deleteOf(d.id) else attachments.deleteExcept(d.id, keep)
            attachments.upsertAll(d.attachments.mapIndexed { i, a -> a.copy(entryId = d.id, sortOrder = i) })
        }
        previous.filter { it.id !in keep }.forEach { media.delete(it.fileName) }
        changed()
        touched(at.toLocalDate().toEpochDay(), dayBefore)
    }

    suspend fun trash(ids: List<String>, now: Long = System.currentTimeMillis()) {
        if (ids.isEmpty()) return
        val days = entries.daysOf(ids)
        entries.trash(ids, now); changed(); touched(*days.toTypedArray())
    }

    suspend fun restore(ids: List<String>, now: Long = System.currentTimeMillis()) {
        if (ids.isEmpty()) return
        val days = entries.daysOf(ids)
        entries.restore(ids, now); changed(); touched(*days.toTypedArray())
    }

    suspend fun deleteForever(ids: List<String>) {
        if (ids.isEmpty()) return
        val files = attachments.fileNamesOf(ids)
        val days = entries.daysOf(ids)
        entries.deleteForever(ids)
        files.forEach(media::delete)
        changed()
        touched(*days.toTypedArray())
    }

    suspend fun emptyTrash() = deleteForever(entries.trashedIds())

    /** Removes entries that have sat in the trash for longer than [days] days. */
    suspend fun purgeExpiredTrash(days: Int = 30, now: Long = System.currentTimeMillis()): Int {
        val ids = entries.expiredTrash(now - days * 86_400_000L)
        deleteForever(ids)
        return ids.size
    }

    suspend fun setStarred(id: String, starred: Boolean) { entries.setStarred(id, starred, System.currentTimeMillis()); changed() }

    suspend fun move(ids: List<String>, journalId: String) { if (ids.isNotEmpty()) { entries.move(ids, journalId, System.currentTimeMillis()); changed() } }

    /** Changes the body of an entry in place (ticking a task in the reading view). */
    suspend fun setBody(id: String, body: String) {
        entries.setBody(id, body, Md.wordCount(body), System.currentTimeMillis()); changed()
        entries.dayOf(id)?.let { touched(it) }
    }

    /** A copy of [id] dated now, with its own copies of the photos and voice notes. */
    suspend fun duplicate(id: String): String? {
        val d = load(id) ?: return null
        val newId = UUID.randomUUID().toString()
        val copies = d.attachments.mapNotNull { a ->
            val src = media.fileOrNull(a.fileName)?.takeIf { it.exists() } ?: return@mapNotNull null
            val ext = a.fileName.substringAfterLast('.', "")
            val name = UUID.randomUUID().toString() + if (ext.isNotEmpty()) ".$ext" else ""
            src.copyTo(File(media.dir, name))
            a.copy(id = UUID.randomUUID().toString(), entryId = newId, fileName = name)
        }
        save(d.copy(id = newId, title = d.title.ifBlank { "" }, createdAt = System.currentTimeMillis(), attachments = copies, deletedAt = null))
        return newId
    }

    suspend fun countOnDay(epochDay: Long) = entries.countOnDay(epochDay)

    // ---- journals ------------------------------------------------------------------------------------------

    suspend fun journalsOnce(): List<JournalEntity> = journalsDao.all()

    /** Makes sure there is at least one journal and returns the id of the one to use by default. */
    suspend fun ensureDefaults(preferred: String = ""): String {
        if (journalsDao.count() == 0) {
            journalsDao.upsert(JournalEntity(UUID.randomUUID().toString(), "Journal", JOURNAL_COLORS[0], 0, System.currentTimeMillis()))
        }
        if (templatesDao.all().isEmpty()) {
            Templates.builtIn.forEachIndexed { i, t ->
                templatesDao.upsert(TemplateEntity(t.id, t.name, t.title, t.body, t.tags.joinToString(","), i))
            }
        }
        val all = journalsDao.all()
        return all.firstOrNull { it.id == preferred }?.id ?: all.first().id
    }

    suspend fun createJournal(name: String, color: Int): JournalEntity {
        val sort = (journalsDao.all().maxOfOrNull { it.sortOrder } ?: -1) + 1
        val j = JournalEntity(UUID.randomUUID().toString(), name.trim().ifBlank { "Journal" }, color, sort, System.currentTimeMillis())
        journalsDao.upsert(j)
        return j
    }

    suspend fun updateJournal(id: String, name: String, color: Int) {
        val j = journalsDao.get(id) ?: return
        journalsDao.upsert(j.copy(name = name.trim().ifBlank { j.name }, color = color))
    }

    /** Deletes a journal. Its entries move to [moveTo], or are deleted with it when [moveTo] is null. The last journal can't be deleted. */
    suspend fun deleteJournal(id: String, moveTo: String?): Boolean {
        if (journalsDao.count() <= 1) return false
        val ids = entries.idsInJournal(id)
        if (moveTo != null) {
            db.withTransaction { entries.move(ids, moveTo, System.currentTimeMillis()); journalsDao.delete(id) }
        } else {
            val files = attachments.fileNamesOf(ids)
            journalsDao.delete(id)
            files.forEach(media::delete)
        }
        return true
    }

    // ---- tags ----------------------------------------------------------------------------------------------

    suspend fun renameTag(old: String, new: String) {
        val to = TagNames.normalize(new)
        if (to.isEmpty() || to == old) return
        tagsDao.rename(old, to, System.currentTimeMillis())
    }

    suspend fun deleteTag(tag: String) {
        db.withTransaction {
            tagsDao.touchEntriesWith(tag, System.currentTimeMillis())
            tagsDao.delete(tag)
        }
    }

    // ---- people --------------------------------------------------------------------------------------------

    suspend fun renamePerson(old: String, new: String) {
        val to = TagNames.normalize(new)
        if (to.isEmpty() || to == old) return
        peopleDao.rename(old, to, System.currentTimeMillis())
    }

    suspend fun deletePerson(person: String) {
        db.withTransaction {
            peopleDao.touchEntriesWith(person, System.currentTimeMillis())
            peopleDao.delete(person)
        }
    }

    // ---- templates -----------------------------------------------------------------------------------------

    suspend fun saveTemplate(t: EntryTemplate) {
        val existing = templatesDao.get(t.id)
        val sort = existing?.sortOrder ?: (templatesDao.all().maxOfOrNull { it.sortOrder } ?: -1) + 1
        templatesDao.upsert(TemplateEntity(t.id, t.name.trim().ifBlank { "Template" }, t.title, t.body, t.tags.joinToString(","), sort))
    }

    suspend fun deleteTemplate(id: String) = templatesDao.delete(id)

    suspend fun template(id: String): EntryTemplate? =
        Templates.builtIn.firstOrNull { it.id == id }
            ?: templatesDao.get(id)?.let { EntryTemplate(it.id, it.name, it.title, it.body, TagNames.parse(it.tags)) }

    // ---- housekeeping --------------------------------------------------------------------------------------

    /** Files in the media folder that no attachment refers to are deleted. */
    suspend fun sweepOrphanMedia(): Int = media.sweep(attachments.allFileNames().toSet())

    /** A short string that changes whenever anything a backup would contain changes. */
    suspend fun fingerprint(): String {
        val e = entries.fingerprint()
        val m = attachments.totals()
        val j = journalsDao.all()
        val t = templatesDao.all()
        val h = j.fold(17L) { acc, x -> acc * 31 + x.name.hashCode() + x.color + x.sortOrder } * 31 +
            t.fold(7L) { acc, x -> acc * 31 + x.name.hashCode() + x.body.hashCode() + x.title.hashCode() }
        return "${e.n}:${e.sum}:${e.newest}:${m.count}:${m.bytes}:${j.size}:${t.size}:$h"
    }

    companion object {
        /** Calm colors for journals. */
        val JOURNAL_COLORS = listOf(
            0xFF3F7D6B.toInt(), 0xFFC8643B.toInt(), 0xFF4F6FA8.toInt(), 0xFF8E5BA8.toInt(),
            0xFFB8892B.toInt(), 0xFFB04A63.toInt(), 0xFF3F8F9A.toInt(), 0xFF6B7A3A.toInt(),
        )
    }
}
