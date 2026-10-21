package com.naryzach.journal.data.db

import androidx.sqlite.db.SimpleSQLiteQuery

/** What the timeline, search, calendar day list, "on this day" and trash screens ask for. */
data class EntryFilter(
    val journalId: String? = null,
    /** Space-separated words, all of which must appear (in the title, body, a tag or the place); "quoted phrases" stay together. */
    val text: String = "",
    /** The entry must carry every one of these tags. */
    val tags: Set<String> = emptySet(),
    val people: Set<String> = emptySet(),
    /** The entry's mood must be one of these (1..5). */
    val moods: Set<Int> = emptySet(),
    val starredOnly: Boolean = false,
    val withPhotos: Boolean = false,
    val fromDay: Long? = null,
    val toDay: Long? = null,
    val dayEpoch: Long? = null,
    /** "MM-dd": entries from this calendar day in earlier years. */
    val monthDay: String? = null,
    val beforeDay: Long? = null,
    val trashed: Boolean = false,
    val ascending: Boolean = false,
    val limit: Int? = null,
) {
    /** True when something narrows the list beyond "everything in the journal(s)". */
    val isFiltering: Boolean
        get() = text.isNotBlank() || tags.isNotEmpty() || people.isNotEmpty() || moods.isNotEmpty() || starredOnly || withPhotos || fromDay != null || toDay != null

    /** The filters other than the text search and journal, for the "filters" badge. */
    val activeCount: Int
        get() = (if (tags.isNotEmpty()) 1 else 0) + (if (people.isNotEmpty()) 1 else 0) + (if (moods.isNotEmpty()) 1 else 0) + (if (starredOnly) 1 else 0) +
            (if (withPhotos) 1 else 0) + (if (fromDay != null || toDay != null) 1 else 0)
}

object EntryQueries {
    /** Splits a search box into terms; "double quoted" text is one term. */
    fun terms(text: String): List<String> {
        val out = ArrayList<String>()
        val re = Regex("\"([^\"]+)\"|(\\S+)")
        for (m in re.findAll(text)) {
            val t = (m.groups[1]?.value ?: m.groups[2]?.value).orEmpty().trim()
            if (t.isNotEmpty()) out.add(t)
        }
        return out
    }

    private fun like(term: String) = "%" + term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"

    fun list(f: EntryFilter): SimpleSQLiteQuery {
        val args = ArrayList<Any?>()
        val terms = terms(f.text)

        // With a search, the preview is a window of the body around the first match so the reader sees why it matched.
        val preview = if (terms.isEmpty()) "substr(e.body, 1, 700)"
        else {
            args.add(terms.first())
            "substr(e.body, max(1, instr(lower(e.body), lower(?)) - 80), 700)"
        }

        val where = ArrayList<String>()
        where.add(if (f.trashed) "e.deletedAt IS NOT NULL" else "e.deletedAt IS NULL")
        f.journalId?.let { where.add("e.journalId = ?"); args.add(it) }
        f.dayEpoch?.let { where.add("e.dayEpoch = ?"); args.add(it) }
        f.fromDay?.let { where.add("e.dayEpoch >= ?"); args.add(it) }
        f.toDay?.let { where.add("e.dayEpoch <= ?"); args.add(it) }
        f.monthDay?.let { where.add("strftime('%m-%d', e.dayEpoch * 86400, 'unixepoch') = ?"); args.add(it) }
        f.beforeDay?.let { where.add("e.dayEpoch < ?"); args.add(it) }
        if (f.starredOnly) where.add("e.starred = 1")
        if (f.withPhotos) where.add("EXISTS (SELECT 1 FROM attachments a WHERE a.entryId = e.id AND a.kind = 0)")
        if (f.moods.isNotEmpty()) where.add("e.mood IN (${f.moods.joinToString(",") { it.coerceIn(0, 5).toString() }})")
        for (tag in f.tags) {
            where.add("EXISTS (SELECT 1 FROM entry_tags t WHERE t.entryId = e.id AND t.tag = ?)")
            args.add(tag)
        }
        for (person in f.people) {
            where.add("EXISTS (SELECT 1 FROM entry_people ep WHERE ep.entryId = e.id AND ep.person = ?)")
            args.add(person)
        }
        for (term in terms) {
            val p = like(term)
            where.add(
                "(e.title LIKE ? ESCAPE '\\' OR e.body LIKE ? ESCAPE '\\' OR e.placeName LIKE ? ESCAPE '\\' " +
                    "OR EXISTS (SELECT 1 FROM entry_tags t WHERE t.entryId = e.id AND t.tag LIKE ? ESCAPE '\\') " +
                    "OR EXISTS (SELECT 1 FROM entry_people ep WHERE ep.entryId = e.id AND ep.person LIKE ? ESCAPE '\\'))"
            )
            repeat(5) { args.add(p) }
        }

        val order = when {
            f.trashed -> "e.deletedAt DESC"
            f.ascending -> "e.createdAt ASC"
            else -> "e.createdAt DESC"
        }
        val sql = buildString {
            append("SELECT e.id, e.journalId, e.title, ").append(preview).append(" AS preview, e.createdAt, e.zoneId, e.dayEpoch, e.mood, e.starred, e.wordCount, e.placeName, ")
            append("(SELECT COUNT(*) FROM attachments a WHERE a.entryId = e.id AND a.kind = 0) AS photoCount, ")
            append("(SELECT COUNT(*) FROM attachments a WHERE a.entryId = e.id AND a.kind = 1) AS audioCount, ")
            append("(SELECT group_concat(t.tag, ',') FROM entry_tags t WHERE t.entryId = e.id) AS tagsCsv, ")
            append("(SELECT group_concat(ep.person, ',') FROM entry_people ep WHERE ep.entryId = e.id) AS peopleCsv, ")
            append("(SELECT a.fileName FROM attachments a WHERE a.entryId = e.id AND a.kind = 0 ORDER BY a.sortOrder, a.createdAt LIMIT 1) AS firstPhoto, ")
            append("e.deletedAt AS deletedAt FROM entries e WHERE ").append(where.joinToString(" AND "))
            append(" ORDER BY ").append(order)
            f.limit?.let { append(" LIMIT ").append(it) }
        }
        return SimpleSQLiteQuery(sql, args.toTypedArray())
    }
}
