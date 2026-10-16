package com.naryzach.journal.core

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth

/** What the statistics need to know about one entry. Cheap to load for thousands of entries (no text). */
data class EntryStat(
    val epochDay: Long,
    /** Hour of day (0-23) in the entry's own time zone. */
    val hour: Int,
    val words: Int,
    /** 0 = not set, 1 (awful) .. 5 (great). */
    val mood: Int,
    val journalId: String,
    val starred: Boolean,
)

data class Streaks(val current: Int, val longest: Int, val writingDays: Int)

enum class TimeOfDay(val label: String) {
    MORNING("Morning"), AFTERNOON("Afternoon"), EVENING("Evening"), NIGHT("Night");

    companion object {
        fun of(hour: Int): TimeOfDay = when (hour) {
            in 5..11 -> MORNING
            in 12..16 -> AFTERNOON
            in 17..21 -> EVENING
            else -> NIGHT
        }
    }
}

data class MoodPoint(val epochDay: Long, val average: Double)

object Insights {
    /**
     * Consecutive days with an entry. The current streak is still alive if you haven't written *yet* today but did yesterday.
     */
    fun streaks(days: Set<Long>, today: Long): Streaks {
        if (days.isEmpty()) return Streaks(0, 0, 0)
        val sorted = days.sorted()
        var longest = 1
        var run = 1
        for (i in 1 until sorted.size) {
            run = if (sorted[i] == sorted[i - 1] + 1) run + 1 else 1
            if (run > longest) longest = run
        }
        var cursor = when {
            today in days -> today
            today - 1 in days -> today - 1
            else -> return Streaks(0, longest, days.size)
        }
        var current = 0
        while (cursor in days) { current++; cursor-- }
        return Streaks(current, longest, days.size)
    }

    /** Words written per day, for the heat map. */
    fun wordsPerDay(entries: List<EntryStat>): Map<Long, Int> =
        entries.groupingBy { it.epochDay }.fold(0) { acc, e -> acc + e.words }

    /** Entries per weekday, Monday first. */
    fun byWeekday(entries: List<EntryStat>): IntArray {
        val counts = IntArray(7)
        for (e in entries) counts[LocalDate.ofEpochDay(e.epochDay).dayOfWeek.value - 1]++
        return counts
    }

    fun byTimeOfDay(entries: List<EntryStat>): Map<TimeOfDay, Int> {
        val counts = TimeOfDay.entries.associateWith { 0 }.toMutableMap()
        for (e in entries) counts.merge(TimeOfDay.of(e.hour), 1, Int::plus)
        return counts
    }

    /** Mood counts for levels 1..5 (index 0 = level 1). Entries without a mood are left out. */
    fun moodDistribution(entries: List<EntryStat>): IntArray {
        val counts = IntArray(5)
        for (e in entries) if (e.mood in 1..5) counts[e.mood - 1]++
        return counts
    }

    /** The average mood on each day that has any rated entry, oldest first. */
    fun moodSeries(entries: List<EntryStat>, fromDay: Long = Long.MIN_VALUE, toDay: Long = Long.MAX_VALUE): List<MoodPoint> =
        entries.filter { it.mood in 1..5 && it.epochDay in fromDay..toDay }
            .groupBy { it.epochDay }
            .map { (day, list) -> MoodPoint(day, list.map { it.mood }.average()) }
            .sortedBy { it.epochDay }

    /** Smooths a mood series with a trailing window of [window] points so the trend line isn't jagged. */
    fun smooth(series: List<MoodPoint>, window: Int = 5): List<MoodPoint> =
        series.mapIndexed { i, p ->
            val from = maxOf(0, i - window + 1)
            MoodPoint(p.epochDay, series.subList(from, i + 1).map { it.average }.average())
        }

    fun averageMood(entries: List<EntryStat>): Double? =
        entries.filter { it.mood in 1..5 }.map { it.mood }.takeIf { it.isNotEmpty() }?.average()

    /** The weeks (Monday-first columns) the heat map covers, ending with the week of [today]. */
    fun heatmapStart(today: LocalDate, weeks: Int, weekStart: DayOfWeek = DayOfWeek.MONDAY): LocalDate {
        val daysBack = (today.dayOfWeek.value - weekStart.value + 7) % 7
        return today.minusDays(daysBack.toLong()).minusWeeks((weeks - 1).toLong())
    }

    /** 0..4 shade for a day with [words] written, relative to what is typical for this journal. */
    fun heatLevel(words: Int, typical: Int): Int = when {
        words <= 0 -> 0
        typical <= 0 -> 1
        words < typical * 0.5 -> 1
        words < typical -> 2
        words < typical * 2 -> 3
        else -> 4
    }

    /** The median words on days that have any writing; the heat map's idea of a "normal" day. */
    fun typicalWords(perDay: Map<Long, Int>): Int {
        val v = perDay.values.filter { it > 0 }.sorted()
        return if (v.isEmpty()) 0 else v[v.size / 2]
    }

    /** Days of [month] laid out as calendar weeks: a list of 7-slot rows with nulls for days outside the month. */
    fun monthGrid(month: YearMonth, weekStart: DayOfWeek = DayOfWeek.MONDAY): List<List<LocalDate?>> {
        val first = month.atDay(1)
        val lead = (first.dayOfWeek.value - weekStart.value + 7) % 7
        val cells = ArrayList<LocalDate?>()
        repeat(lead) { cells.add(null) }
        for (d in 1..month.lengthOfMonth()) cells.add(month.atDay(d))
        while (cells.size % 7 != 0) cells.add(null)
        return cells.chunked(7)
    }
}
