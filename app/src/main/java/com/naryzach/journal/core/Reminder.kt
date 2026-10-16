package com.naryzach.journal.core

import java.time.DayOfWeek
import java.time.ZonedDateTime

/** A daily writing reminder: a time of day and the weekdays it applies to (bit 0 = Monday ... bit 6 = Sunday). */
data class ReminderSchedule(val hour: Int, val minute: Int, val daysMask: Int = ALL_DAYS) {
    fun includes(day: DayOfWeek): Boolean = daysMask and (1 shl (day.value - 1)) != 0

    /** The first moment strictly after [from] that the reminder should fire, or null if no day is selected. */
    fun next(from: ZonedDateTime): ZonedDateTime? {
        if (daysMask and ALL_DAYS == 0) return null
        for (offset in 0..7) {
            val day = from.plusDays(offset.toLong())
            val at = day.withHour(hour).withMinute(minute).withSecond(0).withNano(0)
            if (at.isAfter(from) && includes(at.dayOfWeek)) return at
        }
        return null
    }

    companion object {
        const val ALL_DAYS = 0b1111111
        fun maskOf(vararg days: DayOfWeek): Int = days.fold(0) { acc, d -> acc or (1 shl (d.value - 1)) }
    }
}
