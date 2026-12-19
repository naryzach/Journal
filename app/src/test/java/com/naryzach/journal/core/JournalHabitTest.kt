package com.naryzach.journal.core

import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitRecordEntity
import com.naryzach.journal.data.db.HabitType
import org.junit.Assert.assertEquals
import org.junit.Test

class JournalHabitTest {
    private fun habit(type: Int = HabitType.YES_NO, target: Double = 1.0) =
        HabitEntity(id = "h", name = "Journal", color = 0, type = type, targetValue = target, journalLinked = true)

    private fun record(value: Double = 1.0, completed: Boolean = true, notes: String = "") =
        HabitRecordEntity("h", 100, value, completed, notes, 0)

    private val keep = JournalHabitAction.Keep
    private val remove = JournalHabitAction.Remove

    // ---- yes / no: completion -------------------------------------------------------------------------------

    @Test fun writing_an_entry_checks_off_a_yes_no_habit() {
        assertEquals(JournalHabitAction.Write(1.0, true), JournalHabit.plan(habit(), null, JournalDay(1, 12), mayLower = true))
    }

    @Test fun a_photo_only_entry_still_counts_for_a_yes_no_habit() {
        // the query counts an entry with an attachment but no words as one that has something in it
        assertEquals(JournalHabitAction.Write(1.0, true), JournalHabit.plan(habit(), null, JournalDay(1, 0), mayLower = true))
    }

    @Test fun an_already_checked_yes_no_habit_is_left_alone() {
        assertEquals(keep, JournalHabit.plan(habit(), record(), JournalDay(2, 300), mayLower = true))
    }

    @Test fun an_unchecked_record_is_completed_by_an_entry() {
        assertEquals(JournalHabitAction.Write(1.0, true), JournalHabit.plan(habit(), record(0.0, false), JournalDay(1, 5), mayLower = true))
    }

    @Test fun deleting_todays_only_entry_takes_the_check_back() {
        assertEquals(remove, JournalHabit.plan(habit(), record(), JournalDay(0, 0), mayLower = true))
    }

    @Test fun a_note_on_the_record_survives_being_unchecked() {
        assertEquals(JournalHabitAction.Write(0.0, false), JournalHabit.plan(habit(), record(notes = "slept badly"), JournalDay(0, 0), mayLower = true))
    }

    @Test fun nothing_written_and_nothing_recorded_changes_nothing() {
        assertEquals(keep, JournalHabit.plan(habit(), null, JournalDay(0, 0), mayLower = true))
    }

    @Test fun an_old_day_is_never_unchecked() {
        // deleting an old entry must not erase a check-off that came from an import or from the person tapping it
        assertEquals(keep, JournalHabit.plan(habit(), record(), JournalDay(0, 0), mayLower = false))
    }

    // ---- numeric: words --------------------------------------------------------------------------------------

    @Test fun words_below_the_target_are_recorded_but_not_complete() {
        assertEquals(JournalHabitAction.Write(120.0, false), JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), null, JournalDay(1, 120), mayLower = true))
    }

    @Test fun reaching_the_target_completes_the_habit() {
        assertEquals(JournalHabitAction.Write(200.0, true), JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(150.0, false), JournalDay(1, 200), mayLower = true))
    }

    @Test fun going_past_the_target_keeps_counting() {
        assertEquals(JournalHabitAction.Write(340.0, true), JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(200.0, true), JournalDay(3, 340), mayLower = true))
    }

    @Test fun an_unchanged_word_count_writes_nothing() {
        assertEquals(keep, JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(120.0, false), JournalDay(1, 120), mayLower = true))
    }

    @Test fun deleting_words_today_lowers_the_count_and_can_undo_the_completion() {
        assertEquals(JournalHabitAction.Write(150.0, false), JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(250.0, true), JournalDay(1, 150), mayLower = true))
    }

    @Test fun trimming_an_old_entry_never_lowers_that_days_count() {
        assertEquals(keep, JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(250.0, true), JournalDay(1, 150), mayLower = false))
    }

    @Test fun a_longer_old_entry_still_raises_that_days_count() {
        assertEquals(JournalHabitAction.Write(260.0, true), JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(150.0, false), JournalDay(1, 260), mayLower = false))
    }

    @Test fun deleting_all_of_todays_words_removes_the_record() {
        assertEquals(remove, JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(80.0, false), JournalDay(0, 0), mayLower = true))
    }

    @Test fun a_photo_only_entry_adds_no_words_to_a_numeric_habit() {
        assertEquals(keep, JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), null, JournalDay(1, 0), mayLower = true))
    }

    @Test fun an_empty_numeric_record_is_not_touched_when_there_are_no_words() {
        assertEquals(keep, JournalHabit.plan(habit(HabitType.NUMERIC, 200.0), record(0.0, false), JournalDay(0, 0), mayLower = true))
    }

    @Test fun a_target_below_one_still_needs_a_word() {
        assertEquals(JournalHabitAction.Write(1.0, true), JournalHabit.plan(habit(HabitType.NUMERIC, 0.0), null, JournalDay(1, 1), mayLower = true))
    }
}
