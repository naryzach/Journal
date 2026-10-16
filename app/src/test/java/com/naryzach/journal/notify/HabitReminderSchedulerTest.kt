package com.naryzach.journal.notify

import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime

class HabitReminderSchedulerTest {

    private val zone = ZoneId.of("UTC")

    private fun habit(
        frequencyType: Int = FrequencyType.EVERY_DAY,
        daysOfWeek: Int = 127,
        reminderTime: String? = "09:00",
    ) = HabitEntity(
        id = "test-habit-123",
        name = "Drink Water",
        color = 0xFF2E7D32.toInt(),
        frequencyType = frequencyType,
        daysOfWeek = daysOfWeek,
        reminderTime = reminderTime,
    )

    @Test
    fun nextTrigger_today_when_time_in_future() {
        val h = habit(reminderTime = "09:00")
        val now = ZonedDateTime.of(LocalDate.of(2026, 10, 16), LocalTime.of(8, 30), zone)

        val next = HabitReminderScheduler.nextTrigger(h, "09:00", now)
        assertNotNull(next)
        assertEquals(LocalDate.of(2026, 10, 16), next!!.toLocalDate())
        assertEquals(LocalTime.of(9, 0), next.toLocalTime())
    }

    @Test
    fun nextTrigger_tomorrow_when_time_in_past() {
        val h = habit(reminderTime = "09:00")
        val now = ZonedDateTime.of(LocalDate.of(2026, 10, 16), LocalTime.of(9, 30), zone)

        val next = HabitReminderScheduler.nextTrigger(h, "09:00", now)
        assertNotNull(next)
        assertEquals(LocalDate.of(2026, 10, 17), next!!.toLocalDate())
        assertEquals(LocalTime.of(9, 0), next.toLocalTime())
    }

    @Test
    fun nextTrigger_specific_days_advances_to_matching_day() {
        // Monday (1) + Wednesday (4) + Friday (16) = 21
        val h = habit(frequencyType = FrequencyType.SPECIFIC_DAYS, daysOfWeek = 21, reminderTime = "07:00")

        // 2026-10-13 was Tuesday
        val tuesday = ZonedDateTime.of(LocalDate.of(2026, 10, 13), LocalTime.of(12, 0), zone)
        val next = HabitReminderScheduler.nextTrigger(h, "07:00", tuesday)

        assertNotNull(next)
        assertEquals(DayOfWeek.WEDNESDAY, next!!.dayOfWeek)
        assertEquals(LocalDate.of(2026, 10, 14), next.toLocalDate())
        assertEquals(LocalTime.of(7, 0), next.toLocalTime())

        // From Friday 2026-10-16 10:00 (past 07:00), next should be next Monday 2026-10-19
        val fridayLate = ZonedDateTime.of(LocalDate.of(2026, 10, 16), LocalTime.of(10, 0), zone)
        val nextAfterFriday = HabitReminderScheduler.nextTrigger(h, "07:00", fridayLate)
        assertNotNull(nextAfterFriday)
        assertEquals(DayOfWeek.MONDAY, nextAfterFriday!!.dayOfWeek)
        assertEquals(LocalDate.of(2026, 10, 19), nextAfterFriday.toLocalDate())
    }

    @Test
    fun nextTrigger_invalid_inputs_return_null() {
        val h = habit()
        assertNull(HabitReminderScheduler.nextTrigger(h, ""))
        assertNull(HabitReminderScheduler.nextTrigger(h, "invalid"))
        assertNull(HabitReminderScheduler.nextTrigger(h, "25:00"))
        assertNull(HabitReminderScheduler.nextTrigger(h, "09:65"))

        val zeroDays = habit(frequencyType = FrequencyType.SPECIFIC_DAYS, daysOfWeek = 0)
        assertNull(HabitReminderScheduler.nextTrigger(zeroDays, "09:00"))
    }

    @Test
    fun notificationId_and_requestCode_are_deterministic_and_positive() {
        val id1 = "habit-water"
        val id2 = "habit-exercise"

        val req1 = HabitReminderScheduler.requestCode(id1)
        val req2 = HabitReminderScheduler.requestCode(id2)
        val notif1 = HabitReminderScheduler.notificationId(id1)
        val notif2 = HabitReminderScheduler.notificationId(id2)

        assertTrue(req1 > 0)
        assertTrue(req2 > 0)
        assertTrue(notif1 > 0)
        assertTrue(notif2 > 0)

        assertNotEquals(41, notif1) // Never collides with journal writing reminder ID 41
        assertNotEquals(41, notif2)
        assertNotEquals(notif1, notif2)
        assertEquals(req1, HabitReminderScheduler.requestCode(id1))
        assertEquals(notif1, HabitReminderScheduler.notificationId(id1))
    }
}
