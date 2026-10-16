package com.naryzach.journal.data

import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitRecordEntity
import com.naryzach.journal.data.db.HabitType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate

class HabitRepositoryTest {

    private fun makeHabit(
        frequencyType: Int = FrequencyType.EVERY_DAY,
        daysOfWeek: Int = 127,
        type: Int = HabitType.YES_NO,
        targetValue: Double = 1.0,
    ) = HabitEntity(
        id = "h1",
        name = "Habit 1",
        color = 0xFF2E7D32.toInt(),
        frequencyType = frequencyType,
        daysOfWeek = daysOfWeek,
        type = type,
        targetValue = targetValue,
    )

    private fun makeRecord(dayEpoch: Long, completed: Boolean = true, value: Double = 1.0) =
        HabitRecordEntity(
            habitId = "h1",
            dayEpoch = dayEpoch,
            value = value,
            completed = completed,
        )

    @Test
    fun daily_habit_streak_counts_consecutive_days() {
        val habit = makeHabit()
        val today = LocalDate.of(2026, 10, 15).toEpochDay()

        // Completed today, yesterday, and day before yesterday
        val records = listOf(
            makeRecord(today),
            makeRecord(today - 1),
            makeRecord(today - 2),
            // missed today - 3
            makeRecord(today - 4),
            makeRecord(today - 5),
            makeRecord(today - 6),
            makeRecord(today - 7),
        )

        val (cur, best) = HabitRepository.calculateStreaks(habit, records, today)
        assertEquals(3, cur)
        assertEquals(4, best)
    }

    @Test
    fun daily_habit_streak_holds_when_today_is_not_done_yet() {
        val habit = makeHabit()
        val today = LocalDate.of(2026, 10, 15).toEpochDay()

        // Today is not completed yet, but yesterday and 2 days before are done
        val records = listOf(
            makeRecord(today - 1),
            makeRecord(today - 2),
            makeRecord(today - 3),
        )

        val (cur, best) = HabitRepository.calculateStreaks(habit, records, today)
        // Streak is 3 because today is still open
        assertEquals(3, cur)
        assertEquals(3, best)
    }

    @Test
    fun specific_days_habit_streak_skips_non_scheduled_days() {
        // Schedule: Mondays (1), Wednesdays (4), Fridays (16) -> 1 | 4 | 16 = 21
        val habit = makeHabit(
            frequencyType = FrequencyType.SPECIFIC_DAYS,
            daysOfWeek = 21,
        )

        // 2026-10-16 is a Friday
        val friday = LocalDate.of(2026, 10, 16).toEpochDay()
        val wednesday = friday - 2
        val monday = friday - 4

        val records = listOf(
            makeRecord(friday),
            makeRecord(wednesday),
            makeRecord(monday),
        )

        val (cur, best) = HabitRepository.calculateStreaks(habit, records, friday)
        assertEquals(3, cur)
        assertEquals(3, best)
    }

    @Test
    fun scheduling_check_correctly_identifies_days() {
        // Monday (1) and Thursday (8) -> 9
        val habit = makeHabit(frequencyType = FrequencyType.SPECIFIC_DAYS, daysOfWeek = 9)

        val monday = LocalDate.of(2026, 10, 12).toEpochDay() // Monday
        val tuesday = LocalDate.of(2026, 10, 13).toEpochDay() // Tuesday
        val thursday = LocalDate.of(2026, 10, 15).toEpochDay() // Thursday

        assertTrue(HabitRepository.isScheduledOn(habit, monday))
        assertFalse(HabitRepository.isScheduledOn(habit, tuesday))
        assertTrue(HabitRepository.isScheduledOn(habit, thursday))
    }

    @Test
    fun completion_rate_calculates_correct_percentage() {
        val habit = makeHabit()
        val today = LocalDate.of(2026, 10, 15).toEpochDay()

        // 15 days out of 30 completed
        val records = (0 until 15).map { makeRecord(today - it) }
        val rate = HabitRepository.calculateCompletionRate(habit, records, today, 30)
        assertEquals(0.5f, rate, 0.001f)
    }
}
