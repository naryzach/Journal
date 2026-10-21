package com.naryzach.journal.data

import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.EntryQueries
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class EntryQueriesTest {
    private fun args(q: androidx.sqlite.db.SimpleSQLiteQuery): List<Any?> {
        // SimpleSQLiteQuery keeps its bind args; read them back through a recording program
        val seen = ArrayList<Any?>()
        q.bindTo(object : androidx.sqlite.db.SupportSQLiteProgram {
            override fun bindNull(index: Int) { seen.add(index - 1, null) }
            override fun bindLong(index: Int, value: Long) { seen.add(index - 1, value) }
            override fun bindDouble(index: Int, value: Double) { seen.add(index - 1, value) }
            override fun bindString(index: Int, value: String) { seen.add(index - 1, value) }
            override fun bindBlob(index: Int, value: ByteArray) { seen.add(index - 1, value) }
            override fun clearBindings() {}
            override fun close() {}
        })
        return seen
    }

    @Test fun terms_split_on_spaces_and_keep_quoted_phrases() {
        assertEquals(listOf("hello", "big world", "x"), EntryQueries.terms("hello \"big world\"  x"))
        assertEquals(emptyList<String>(), EntryQueries.terms("   "))
    }

    @Test fun everything_in_the_journal_hides_the_trash_and_sorts_newest_first() {
        val q = EntryQueries.list(EntryFilter())
        assertTrue(q.sql.contains("e.deletedAt IS NULL"))
        assertTrue(q.sql.endsWith("ORDER BY e.createdAt DESC"))
        assertEquals(0, args(q).size)
    }

    @Test fun trash_view_shows_only_deleted_entries() {
        val q = EntryQueries.list(EntryFilter(trashed = true))
        assertTrue(q.sql.contains("e.deletedAt IS NOT NULL"))
        assertTrue(q.sql.endsWith("ORDER BY e.deletedAt DESC"))
    }

    @Test fun filters_add_conditions_and_arguments_in_placeholder_order() {
        val q = EntryQueries.list(
            EntryFilter(journalId = "J1", text = "rain", tags = setOf("walk"), moods = setOf(4, 5), starredOnly = true, withPhotos = true, fromDay = 100, toDay = 200)
        )
        val a = args(q)
        // the search snippet argument comes first (it sits in the SELECT list), then the WHERE arguments in order
        assertEquals("rain", a[0])
        assertEquals("J1", a[1])
        assertEquals(100L, a[2])
        assertEquals(200L, a[3])
        assertEquals("walk", a[4])
        assertEquals(listOf("%rain%", "%rain%", "%rain%", "%rain%", "%rain%"), a.drop(5))
        assertEquals(q.sql.count { it == '?' }, a.size)
        assertTrue(q.sql.contains("e.mood IN (4,5)"))
        assertTrue(q.sql.contains("e.starred = 1"))
        assertTrue(q.sql.contains("a.kind = 0"))
    }

    @Test fun filter_by_people() {
        val q = EntryQueries.list(EntryFilter(people = setOf("Alice", "Bob")))
        assertTrue(q.sql.contains("entry_people"))
        assertEquals(listOf("Alice", "Bob"), args(q))
    }

    @Test fun every_word_must_match() {
        val q = EntryQueries.list(EntryFilter(text = "red \"blue door\""))
        assertEquals(2, Regex("e.title LIKE").findAll(q.sql).count())
    }

    @Test fun like_wildcards_in_the_search_text_are_escaped() {
        val a = args(EntryQueries.list(EntryFilter(text = "50%_off")))
        assertTrue(a.contains("%50\\%\\_off%"))
    }

    @Test fun on_this_day_and_day_filters() {
        val q = EntryQueries.list(EntryFilter(monthDay = "10-12", beforeDay = 20_000, ascending = true, limit = 5))
        assertTrue(q.sql.contains("strftime('%m-%d', e.dayEpoch * 86400, 'unixepoch') = ?"))
        assertTrue(q.sql.contains("e.dayEpoch < ?"))
        assertTrue(q.sql.contains("ORDER BY e.createdAt ASC LIMIT 5"))
        assertEquals(listOf<Any?>("10-12", 20_000L), args(q))
        assertFalse(q.sql.contains("instr("))
    }

    @Test fun filter_flags() {
        assertFalse(EntryFilter().isFiltering)
        assertTrue(EntryFilter(text = "x").isFiltering)
        assertEquals(2, EntryFilter(tags = setOf("a"), starredOnly = true, text = "ignored").activeCount)
    }
}
