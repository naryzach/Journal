package com.naryzach.journal.core

import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitRecordEntity
import com.naryzach.journal.data.db.HabitType

/** What one day of journaling adds up to: entries that have something in them, and the words across all of them. */
data class JournalDay(val entries: Int, val words: Int)

/** What to do with a journal-linked habit's record for one day. */
sealed interface JournalHabitAction {
    /** The record already says the right thing. */
    data object Keep : JournalHabitAction

    data class Write(val value: Double, val completed: Boolean) : JournalHabitAction

    data object Remove : JournalHabitAction
}

/**
 * A habit that is "linked to journaling" fills itself in from the entries written that day:
 *  - a yes/no habit is checked off once there is an entry with something in it;
 *  - a numeric habit counts the words, and completes when they reach the target.
 *
 * Only today's record (or a later one) follows the entries downward, so an entry that is deleted or shortened today puts the habit back.
 * A record for a day that is already over is only ever raised: trimming or deleting an old entry must not erase a streak (or a check-off
 * that came from an import or from the person tapping it).
 */
object JournalHabit {
    fun plan(habit: HabitEntity, existing: HabitRecordEntity?, day: JournalDay, mayLower: Boolean): JournalHabitAction {
        val target = habit.targetValue.coerceAtLeast(1.0)

        if (habit.type == HabitType.NUMERIC) {
            if (day.words > 0) {
                val words = day.words.toDouble()
                val value = if (mayLower) words else maxOf(words, existing?.value ?: 0.0)
                val completed = value >= target
                return if (existing != null && existing.value == value && existing.completed == completed) JournalHabitAction.Keep
                else JournalHabitAction.Write(value, completed)
            }
            return clear(existing, mayLower) { it.value > 0.0 || it.completed }
        }

        if (day.entries > 0) {
            return if (existing?.completed == true) JournalHabitAction.Keep else JournalHabitAction.Write(target, true)
        }
        return clear(existing, mayLower) { it.completed }
    }

    /** Nothing was written on the day: take back what an earlier entry filled in, unless that is not allowed or nothing is there. */
    private fun clear(existing: HabitRecordEntity?, mayLower: Boolean, hasProgress: (HabitRecordEntity) -> Boolean): JournalHabitAction {
        if (!mayLower || existing == null || !hasProgress(existing)) return JournalHabitAction.Keep
        return if (existing.notes.isBlank()) JournalHabitAction.Remove else JournalHabitAction.Write(0.0, false)
    }
}
