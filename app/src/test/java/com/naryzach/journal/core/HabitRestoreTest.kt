package com.naryzach.journal.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HabitRestoreTest {
    @Test fun a_check_off_that_is_not_here_yet_is_always_taken() {
        assertTrue(HabitRestore.incomingWins(null, 0))
        assertTrue(HabitRestore.incomingWins(null, 1_700_000_000_000))
    }

    @Test fun only_a_newer_check_off_replaces_the_one_on_the_phone() {
        assertTrue(HabitRestore.incomingWins(1_000, 2_000))
        assertFalse(HabitRestore.incomingWins(2_000, 1_000))
    }

    @Test fun a_tie_keeps_the_phones_copy() {
        assertFalse(HabitRestore.incomingWins(5_000, 5_000))
    }

    @Test fun a_backup_without_timestamps_never_beats_a_real_edit() {
        // check-offs written by older backups have updatedAt = 0
        assertFalse(HabitRestore.incomingWins(1_700_000_000_000, 0))
    }
}
