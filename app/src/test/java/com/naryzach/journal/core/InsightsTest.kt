package com.naryzach.journal.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.ZonedDateTime

private fun stat(day: Long, words: Int = 100, mood: Int = 0, hour: Int = 9, journal: String = "j") = EntryStat(day, hour, words, mood, journal, false)

class InsightsTest {
    @Test fun streak_counts_back_from_today() {
        val s = Insights.streaks(setOf(8L, 9, 10), today = 10)
        assertEquals(3, s.current)
        assertEquals(3, s.longest)
        assertEquals(3, s.writingDays)
    }

    @Test fun streak_survives_until_the_end_of_today() {
        // nothing yet today, but yesterday and the day before: still alive
        assertEquals(2, Insights.streaks(setOf(8L, 9), today = 10).current)
        // two days ago was the last: broken
        assertEquals(0, Insights.streaks(setOf(7L, 8), today = 10).current)
    }

    @Test fun longest_streak_is_found_in_the_past() {
        val s = Insights.streaks(setOf(1L, 2, 3, 4, 5, 10, 11, 20), today = 21)
        assertEquals(5, s.longest)
        assertEquals(1, s.current) // 20 was yesterday
        assertEquals(8, s.writingDays)
    }

    @Test fun empty_journal_has_no_streaks() {
        val s = Insights.streaks(emptySet(), today = 5)
        assertEquals(Streaks(0, 0, 0), s)
    }

    @Test fun words_per_day_adds_up_entries() {
        val m = Insights.wordsPerDay(listOf(stat(1, 50), stat(1, 70), stat(2, 10)))
        assertEquals(120, m[1L])
        assertEquals(10, m[2L])
    }

    @Test fun weekdays_are_monday_first() {
        val monday = LocalDate.of(2026, 10, 12).toEpochDay()
        val counts = Insights.byWeekday(listOf(stat(monday), stat(monday), stat(monday + 6)))
        assertArrayEquals(intArrayOf(2, 0, 0, 0, 0, 0, 1), counts)
    }

    @Test fun time_of_day_buckets() {
        val c = Insights.byTimeOfDay(listOf(stat(1, hour = 6), stat(1, hour = 13), stat(1, hour = 19), stat(1, hour = 23), stat(1, hour = 3)))
        assertEquals(1, c[TimeOfDay.MORNING])
        assertEquals(1, c[TimeOfDay.AFTERNOON])
        assertEquals(1, c[TimeOfDay.EVENING])
        assertEquals(2, c[TimeOfDay.NIGHT])
    }

    @Test fun mood_distribution_and_series() {
        val e = listOf(stat(1, mood = 5), stat(1, mood = 3), stat(2, mood = 4), stat(3, mood = 0))
        assertArrayEquals(intArrayOf(0, 0, 1, 1, 1), Insights.moodDistribution(e))
        val series = Insights.moodSeries(e)
        assertEquals(listOf(1L, 2L), series.map { it.epochDay })
        assertEquals(4.0, series[0].average, 0.0001)
        assertEquals(4.0, Insights.averageMood(e)!!, 0.0001)
        assertNull(Insights.averageMood(listOf(stat(1, mood = 0))))
    }

    @Test fun mood_series_can_be_windowed_and_smoothed() {
        val e = (1L..10L).map { stat(it, mood = if (it % 2L == 0L) 5 else 1) }
        assertEquals(3, Insights.moodSeries(e, fromDay = 4, toDay = 6).size)
        val smooth = Insights.smooth(Insights.moodSeries(e), window = 4)
        assertEquals(3.0, smooth.last().average, 0.0001)
    }

    @Test fun heat_levels_are_relative_to_a_typical_day() {
        assertEquals(0, Insights.heatLevel(0, 100))
        assertEquals(1, Insights.heatLevel(20, 100))
        assertEquals(2, Insights.heatLevel(80, 100))
        assertEquals(3, Insights.heatLevel(150, 100))
        assertEquals(4, Insights.heatLevel(500, 100))
        assertEquals(1, Insights.heatLevel(5, 0))
        assertEquals(100, Insights.typicalWords(mapOf(1L to 50, 2L to 100, 3L to 400, 4L to 0)))
    }

    @Test fun heat_map_starts_on_a_week_boundary() {
        val today = LocalDate.of(2026, 10, 14) // a Wednesday
        val start = Insights.heatmapStart(today, weeks = 4)
        assertEquals(DayOfWeek.MONDAY, start.dayOfWeek)
        assertEquals(LocalDate.of(2026, 9, 21), start)
        assertEquals(DayOfWeek.SUNDAY, Insights.heatmapStart(today, 4, DayOfWeek.SUNDAY).dayOfWeek)
    }

    @Test fun month_grid_pads_to_whole_weeks() {
        val grid = Insights.monthGrid(YearMonth.of(2026, 10)) // Oct 1 is a Thursday
        assertTrue(grid.all { it.size == 7 })
        assertEquals(listOf(null, null, null), grid[0].take(3))
        assertEquals(LocalDate.of(2026, 10, 1), grid[0][3])
        assertEquals(31, grid.flatten().filterNotNull().size)
        assertEquals(LocalDate.of(2026, 10, 31), grid.flatten().filterNotNull().last())
        // Sunday-first puts October 1 in the fifth column
        assertEquals(LocalDate.of(2026, 10, 1), Insights.monthGrid(YearMonth.of(2026, 10), DayOfWeek.SUNDAY)[0][4])
    }
}

class ReminderTest {
    private val zone = ZoneId.of("America/Los_Angeles")
    private fun at(y: Int, m: Int, d: Int, h: Int, min: Int) = ZonedDateTime.of(y, m, d, h, min, 0, 0, zone)

    @Test fun later_today_when_the_time_has_not_come() {
        val next = ReminderSchedule(20, 0).next(at(2026, 10, 13, 9, 0))!!
        assertEquals(at(2026, 10, 13, 20, 0), next)
    }

    @Test fun tomorrow_when_it_has_passed_or_is_exactly_now() {
        assertEquals(at(2026, 10, 14, 20, 0), ReminderSchedule(20, 0).next(at(2026, 10, 13, 21, 0)))
        assertEquals(at(2026, 10, 14, 20, 0), ReminderSchedule(20, 0).next(at(2026, 10, 13, 20, 0)))
    }

    @Test fun only_the_chosen_weekdays() {
        val weekdays = ReminderSchedule(8, 30, ReminderSchedule.maskOf(DayOfWeek.MONDAY, DayOfWeek.WEDNESDAY))
        // 2026-10-13 is a Tuesday: next is Wednesday
        assertEquals(at(2026, 10, 14, 8, 30), weekdays.next(at(2026, 10, 13, 12, 0)))
        // after Wednesday's time: next Monday
        assertEquals(at(2026, 10, 19, 8, 30), weekdays.next(at(2026, 10, 14, 9, 0)))
    }

    @Test fun no_days_means_no_reminder() {
        assertNull(ReminderSchedule(8, 0, 0).next(at(2026, 10, 13, 0, 0)))
    }

    @Test fun keeps_the_wall_clock_time_across_a_clock_change() {
        // US clocks go back on 2026-11-01: 20:00 stays 20:00
        val next = ReminderSchedule(20, 0).next(at(2026, 10, 31, 21, 0))!!
        assertEquals(20, next.hour)
        assertEquals(1, next.dayOfMonth)
    }
}
