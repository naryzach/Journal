package com.naryzach.journal.data.db

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.RawQuery
import androidx.room.Transaction
import androidx.room.Upsert
import androidx.sqlite.db.SupportSQLiteQuery
import com.naryzach.journal.core.EntryStat
import kotlinx.coroutines.flow.Flow

@Dao
interface JournalDao {
    @Query("SELECT * FROM journals ORDER BY sortOrder, createdAt")
    fun observeAll(): Flow<List<JournalEntity>>

    @Query("SELECT * FROM journals ORDER BY sortOrder, createdAt")
    suspend fun all(): List<JournalEntity>

    @Query("SELECT * FROM journals WHERE id = :id")
    suspend fun get(id: String): JournalEntity?

    @Upsert
    suspend fun upsert(journal: JournalEntity)

    @Query("DELETE FROM journals WHERE id = :id")
    suspend fun delete(id: String)

    @Query("DELETE FROM journals")
    suspend fun deleteAll()

    @Query("SELECT COUNT(*) FROM journals")
    suspend fun count(): Int

    @Query("SELECT journalId, COUNT(*) AS count FROM entries WHERE deletedAt IS NULL GROUP BY journalId")
    fun observeCounts(): Flow<List<JournalCount>>
}

data class JournalCount(val journalId: String, val count: Int)

data class JournalTotals(val entries: Int, val words: Int)

@Dao
interface EntryDao {
    @Upsert
    suspend fun upsert(entry: EntryEntity)

    @Upsert
    suspend fun upsertAll(entries: List<EntryEntity>)

    @Query("SELECT * FROM entries WHERE id = :id")
    suspend fun get(id: String): EntryEntity?

    @Query("SELECT * FROM entries WHERE id = :id")
    fun observe(id: String): Flow<EntryEntity?>

    @RawQuery(observedEntities = [EntryEntity::class, AttachmentEntity::class, EntryTagEntity::class])
    fun observeRows(query: SupportSQLiteQuery): Flow<List<EntryRow>>

    @RawQuery(observedEntities = [EntryEntity::class, AttachmentEntity::class, EntryTagEntity::class])
    suspend fun rows(query: SupportSQLiteQuery): List<EntryRow>

    @Query("SELECT dayEpoch AS epochDay, hour, wordCount AS words, mood, journalId, starred FROM entries WHERE deletedAt IS NULL")
    fun observeStats(): Flow<List<EntryStat>>

    @Query("UPDATE entries SET deletedAt = :time, updatedAt = :time WHERE id IN (:ids)")
    suspend fun trash(ids: List<String>, time: Long)

    @Query("UPDATE entries SET deletedAt = NULL, updatedAt = :time WHERE id IN (:ids)")
    suspend fun restore(ids: List<String>, time: Long)

    @Query("DELETE FROM entries WHERE id IN (:ids)")
    suspend fun deleteForever(ids: List<String>)

    @Query("SELECT id FROM entries WHERE deletedAt IS NOT NULL")
    suspend fun trashedIds(): List<String>

    @Query("SELECT id FROM entries WHERE deletedAt IS NOT NULL AND deletedAt < :before")
    suspend fun expiredTrash(before: Long): List<String>

    @Query("UPDATE entries SET starred = :starred, updatedAt = :now WHERE id = :id")
    suspend fun setStarred(id: String, starred: Boolean, now: Long)

    @Query("UPDATE entries SET journalId = :journalId, updatedAt = :now WHERE id IN (:ids)")
    suspend fun move(ids: List<String>, journalId: String, now: Long)

    @Query("UPDATE entries SET body = :body, wordCount = :words, updatedAt = :now WHERE id = :id")
    suspend fun setBody(id: String, body: String, words: Int, now: Long)

    @Query("SELECT COUNT(*) FROM entries WHERE deletedAt IS NULL")
    fun observeCount(): Flow<Int>

    @Query("SELECT COUNT(*) FROM entries WHERE deletedAt IS NULL")
    suspend fun count(): Int

    @Query("SELECT COUNT(*) FROM entries WHERE deletedAt IS NOT NULL")
    fun observeTrashCount(): Flow<Int>

    @Query("SELECT COUNT(*) FROM entries WHERE dayEpoch = :day AND deletedAt IS NULL")
    suspend fun countOnDay(day: Long): Int

    /** What was journaled on [day]: entries with a word or an attachment in them, and the words across all of the day's entries. */
    @Query(
        "SELECT COUNT(*) AS entries, COALESCE(SUM(e.wordCount), 0) AS words FROM entries e WHERE e.dayEpoch = :day AND e.deletedAt IS NULL " +
            "AND (e.wordCount > 0 OR EXISTS (SELECT 1 FROM attachments a WHERE a.entryId = e.id))"
    )
    suspend fun journalTotals(day: Long): JournalTotals

    @Query("SELECT dayEpoch FROM entries WHERE id = :id")
    suspend fun dayOf(id: String): Long?

    @Query("SELECT DISTINCT dayEpoch FROM entries WHERE id IN (:ids)")
    suspend fun daysOf(ids: List<String>): List<Long>

    @Query("SELECT * FROM entries ORDER BY createdAt, id LIMIT :limit OFFSET :offset")
    suspend fun page(limit: Int, offset: Int): List<EntryEntity>

    @Query("SELECT id FROM entries")
    suspend fun allIds(): List<String>

    @Query("SELECT * FROM entries WHERE id IN (:ids)")
    suspend fun getMany(ids: List<String>): List<EntryEntity>

    @Query("SELECT id FROM entries WHERE journalId = :journalId")
    suspend fun idsInJournal(journalId: String): List<String>

    @Query("SELECT id, updatedAt FROM entries")
    suspend fun idsWithUpdated(): List<IdUpdated>

    @Query("DELETE FROM entries")
    suspend fun deleteAll()

    @Query("SELECT COUNT(*) AS n, COALESCE(SUM(updatedAt / 1000), 0) AS sum, COALESCE(MAX(updatedAt), 0) AS newest FROM entries")
    suspend fun fingerprint(): EntryFingerprint
}

data class IdUpdated(val id: String, val updatedAt: Long)
data class EntryFingerprint(val n: Int, val sum: Long, val newest: Long)

@Dao
interface TagDao {
    @Query("SELECT t.tag AS tag, COUNT(*) AS count FROM entry_tags t JOIN entries e ON e.id = t.entryId WHERE e.deletedAt IS NULL GROUP BY t.tag ORDER BY count DESC, t.tag")
    fun observeCounts(): Flow<List<TagCount>>

    @Query("SELECT tag FROM entry_tags WHERE entryId = :entryId ORDER BY tag")
    suspend fun of(entryId: String): List<String>

    @Query("SELECT tag FROM entry_tags WHERE entryId = :entryId ORDER BY tag")
    fun observeOf(entryId: String): Flow<List<String>>

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insertAll(tags: List<EntryTagEntity>)

    @Query("DELETE FROM entry_tags WHERE entryId = :entryId")
    suspend fun clear(entryId: String)

    @Query("SELECT * FROM entry_tags")
    suspend fun all(): List<EntryTagEntity>

    @Query("UPDATE entries SET updatedAt = :now WHERE id IN (SELECT entryId FROM entry_tags WHERE tag = :tag)")
    suspend fun touchEntriesWith(tag: String, now: Long)

    @Query("UPDATE OR IGNORE entry_tags SET tag = :to WHERE tag = :from")
    suspend fun renameRaw(from: String, to: String)

    @Query("DELETE FROM entry_tags WHERE tag = :tag")
    suspend fun delete(tag: String)

    @Query("DELETE FROM entry_tags")
    suspend fun deleteAll()

    /** Renames [from] to [to], merging into [to] if some entries already have both. */
    @Transaction
    suspend fun rename(from: String, to: String, now: Long) {
        touchEntriesWith(from, now)
        renameRaw(from, to)
        delete(from)
    }
}

@Dao
interface PersonDao {
    @Query("SELECT person, COUNT(DISTINCT entryId) AS count FROM entry_people WHERE entryId IN (SELECT id FROM entries WHERE deletedAt IS NULL) GROUP BY person ORDER BY count DESC, person")
    fun observeCounts(): Flow<List<PersonCount>>

    @Query("SELECT person FROM entry_people WHERE entryId = :entryId ORDER BY person")
    suspend fun of(entryId: String): List<String>

    @Query("SELECT person FROM entry_people WHERE entryId = :entryId ORDER BY person")
    fun observeOf(entryId: String): Flow<List<String>>

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insertAll(people: List<EntryPersonEntity>)

    @Query("DELETE FROM entry_people WHERE entryId = :entryId")
    suspend fun clear(entryId: String)

    @Query("SELECT * FROM entry_people")
    suspend fun all(): List<EntryPersonEntity>

    @Query("UPDATE entries SET updatedAt = :now WHERE id IN (SELECT entryId FROM entry_people WHERE person = :person)")
    suspend fun touchEntriesWith(person: String, now: Long)

    @Query("UPDATE OR IGNORE entry_people SET person = :to WHERE person = :from")
    suspend fun renameRaw(from: String, to: String)

    @Query("DELETE FROM entry_people WHERE person = :person")
    suspend fun delete(person: String)

    @Query("DELETE FROM entry_people")
    suspend fun deleteAll()

    @Transaction
    suspend fun rename(from: String, to: String, now: Long) {
        touchEntriesWith(from, now)
        renameRaw(from, to)
        delete(from)
    }
}

@Dao
interface AttachmentDao {
    @Query("SELECT * FROM attachments WHERE entryId = :entryId ORDER BY sortOrder, createdAt")
    suspend fun of(entryId: String): List<AttachmentEntity>

    @Query("SELECT * FROM attachments WHERE entryId = :entryId ORDER BY sortOrder, createdAt")
    fun observeOf(entryId: String): Flow<List<AttachmentEntity>>

    @Upsert
    suspend fun upsertAll(list: List<AttachmentEntity>)

    @Query("DELETE FROM attachments WHERE entryId = :entryId AND id NOT IN (:keep)")
    suspend fun deleteExcept(entryId: String, keep: List<String>)

    @Query("DELETE FROM attachments WHERE entryId = :entryId")
    suspend fun deleteOf(entryId: String)

    @Query("SELECT * FROM attachments")
    suspend fun all(): List<AttachmentEntity>

    @Query("SELECT * FROM attachments WHERE entryId IN (:ids)")
    suspend fun ofEntries(ids: List<String>): List<AttachmentEntity>

    @Query("SELECT fileName FROM attachments")
    suspend fun allFileNames(): List<String>

    @Query("SELECT fileName FROM attachments WHERE entryId IN (:ids)")
    suspend fun fileNamesOf(ids: List<String>): List<String>

    @Query("SELECT COUNT(*) AS count, COALESCE(SUM(sizeBytes), 0) AS bytes FROM attachments")
    fun observeTotals(): Flow<MediaTotals>

    @Query("SELECT COUNT(*) AS count, COALESCE(SUM(sizeBytes), 0) AS bytes FROM attachments")
    suspend fun totals(): MediaTotals

    @Query("DELETE FROM attachments")
    suspend fun deleteAll()
}

@Dao
interface TemplateDao {
    @Query("SELECT * FROM templates ORDER BY sortOrder, name")
    fun observeAll(): Flow<List<TemplateEntity>>

    @Query("SELECT * FROM templates ORDER BY sortOrder, name")
    suspend fun all(): List<TemplateEntity>

    @Query("SELECT * FROM templates WHERE id = :id")
    suspend fun get(id: String): TemplateEntity?

    @Upsert
    suspend fun upsert(template: TemplateEntity)

    @Query("DELETE FROM templates WHERE id = :id")
    suspend fun delete(id: String)

    @Query("DELETE FROM templates")
    suspend fun deleteAll()
}

@Dao
interface HabitDao {
    @Query("SELECT * FROM habits WHERE archived = 0 ORDER BY sortOrder, createdAt")
    fun observeActive(): Flow<List<HabitEntity>>

    @Query("SELECT * FROM habits ORDER BY sortOrder, createdAt")
    fun observeAll(): Flow<List<HabitEntity>>

    @Query("SELECT * FROM habits WHERE id = :id")
    suspend fun get(id: String): HabitEntity?

    @Query("SELECT * FROM habits ORDER BY sortOrder, createdAt")
    suspend fun all(): List<HabitEntity>

    @Query("SELECT * FROM habits WHERE archived = 0 ORDER BY sortOrder, createdAt")
    suspend fun activeHabits(): List<HabitEntity>

    @Upsert
    suspend fun upsert(habit: HabitEntity)

    @Upsert
    suspend fun upsertAll(habits: List<HabitEntity>)

    @Query("DELETE FROM habits WHERE id = :id")
    suspend fun delete(id: String)

    @Query("DELETE FROM habits")
    suspend fun deleteAll()

    @Query("SELECT * FROM habit_records WHERE dayEpoch = :dayEpoch")
    fun observeRecordsForDay(dayEpoch: Long): Flow<List<HabitRecordEntity>>

    @Query("SELECT * FROM habit_records WHERE dayEpoch = :dayEpoch")
    suspend fun recordsForDay(dayEpoch: Long): List<HabitRecordEntity>

    @Query("SELECT * FROM habit_records WHERE habitId = :habitId ORDER BY dayEpoch DESC")
    fun observeRecordsForHabit(habitId: String): Flow<List<HabitRecordEntity>>

    @Query("SELECT * FROM habit_records WHERE habitId = :habitId ORDER BY dayEpoch DESC")
    suspend fun recordsForHabit(habitId: String): List<HabitRecordEntity>

    @Query("SELECT * FROM habit_records WHERE dayEpoch BETWEEN :startDay AND :endDay")
    fun observeRecordsBetween(startDay: Long, endDay: Long): Flow<List<HabitRecordEntity>>

    @Query("SELECT * FROM habit_records WHERE dayEpoch BETWEEN :startDay AND :endDay")
    suspend fun recordsBetween(startDay: Long, endDay: Long): List<HabitRecordEntity>

    @Query("SELECT * FROM habit_records WHERE completed = 1")
    fun observeCompletedRecords(): Flow<List<HabitRecordEntity>>

    @Query("SELECT * FROM habit_records")
    suspend fun allRecords(): List<HabitRecordEntity>

    @Upsert
    suspend fun upsertRecord(record: HabitRecordEntity)

    @Upsert
    suspend fun upsertRecords(records: List<HabitRecordEntity>)

    @Query("DELETE FROM habit_records WHERE habitId = :habitId AND dayEpoch = :dayEpoch")
    suspend fun deleteRecord(habitId: String, dayEpoch: Long)

    @Query("DELETE FROM habit_records")
    suspend fun deleteAllRecords()
}

