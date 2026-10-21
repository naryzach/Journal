package com.naryzach.journal.core

/** Rules for putting habit data from a backup back on the phone. */
object HabitRestore {
    /**
     * A check-off from a backup replaces the one on the phone only when it is newer, so merging an older backup can't roll
     * back today's changes. On a tie the phone's copy stays.
     */
    fun incomingWins(localUpdatedAt: Long?, incomingUpdatedAt: Long): Boolean = localUpdatedAt == null || incomingUpdatedAt > localUpdatedAt
}
