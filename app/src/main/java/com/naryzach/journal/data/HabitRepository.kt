package com.naryzach.journal.data

import com.naryzach.journal.data.db.AppDatabase
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitRecordEntity
import com.naryzach.journal.data.db.HabitType
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import java.time.DayOfWeek
import java.time.LocalDate

data class HabitProgress(
    val habit: HabitEntity,
    val record: HabitRecordEntity?,
    val isScheduled: Boolean,
    val currentStreak: Int,
    val bestStreak: Int,
    val completionRate30Days: Float,
) {
    val isCompleted: Boolean get() = record?.completed == true
    val currentValue: Double get() = record?.value ?: 0.0
    val progressFraction: Float
        get() = if (habit.targetValue > 0) (currentValue / habit.targetValue).toFloat().coerceIn(0f, 1f) else if (isCompleted) 1f else 0f
}

class HabitRepository(private val db: AppDatabase) {
    private val dao = db.habitDao()

    var onChanged: (() -> Unit)? = null
    var onHabitCompleted: ((String) -> Unit)? = null
    /** A habit was deleted or archived (or wiped by a restore): its reminder alarm and notification should go too. */
    var onHabitRemoved: ((String) -> Unit)? = null
    private fun changed() { onChanged?.invoke() }

    fun removed(habitIds: Collection<String>) { habitIds.forEach { onHabitRemoved?.invoke(it) } }

    val activeHabits: Flow<List<HabitEntity>> = dao.observeActive()
    val allHabits: Flow<List<HabitEntity>> = dao.observeAll()

    suspend fun getActiveHabits(): List<HabitEntity> = dao.activeHabits()

    fun observeHabit(id: String): Flow<HabitEntity?> = kotlinx.coroutines.flow.flow {
        allHabits.collect { list -> emit(list.firstOrNull { it.id == id }) }
    }

    suspend fun getHabit(id: String): HabitEntity? = dao.get(id)

    fun observeRecordsForDay(dayEpoch: Long): Flow<List<HabitRecordEntity>> = dao.observeRecordsForDay(dayEpoch)

    fun observeRecordsForHabit(habitId: String): Flow<List<HabitRecordEntity>> = dao.observeRecordsForHabit(habitId)

    fun observeRecordsBetween(startDay: Long, endDay: Long): Flow<List<HabitRecordEntity>> = dao.observeRecordsBetween(startDay, endDay)

    fun observeCompletedRecords(): Flow<List<HabitRecordEntity>> = dao.observeCompletedRecords()

    /** Observes habits with their progress, streaks and status for a given [dayEpoch]. */
    fun observeHabitsForDay(dayEpoch: Long, todayEpoch: Long = LocalDate.now().toEpochDay()): Flow<List<HabitProgress>> {
        return combine(dao.observeActive(), dao.observeRecordsForDay(dayEpoch), allRecordsFlow()) { habits, dayRecords, allRecords ->
            val recordsByHabit = allRecords.groupBy { it.habitId }
            val dayRecordsByHabit = dayRecords.associateBy { it.habitId }

            habits.map { habit ->
                val habitAllRecords = recordsByHabit[habit.id].orEmpty()
                val record = dayRecordsByHabit[habit.id]
                val isScheduled = isScheduledOn(habit, dayEpoch)
                val (curStreak, bestStreak) = calculateStreaks(habit, habitAllRecords, todayEpoch)
                val rate = calculateCompletionRate(habit, habitAllRecords, todayEpoch, 30)

                HabitProgress(
                    habit = habit,
                    record = record,
                    isScheduled = isScheduled,
                    currentStreak = curStreak,
                    bestStreak = bestStreak,
                    completionRate30Days = rate,
                )
            }
        }
    }

    private fun allRecordsFlow(): Flow<List<HabitRecordEntity>> =
        dao.observeRecordsBetween(0, Long.MAX_VALUE)

    // ---- Actions -----------------------------------------------------------------------------------

    suspend fun toggleHabit(habit: HabitEntity, dayEpoch: Long) {
        val existing = dao.recordsForDay(dayEpoch).firstOrNull { it.habitId == habit.id }
        if (existing != null && existing.completed) {
            // Already completed: toggle off
            if (habit.type == HabitType.YES_NO) {
                dao.deleteRecord(habit.id, dayEpoch)
            } else {
                dao.upsertRecord(existing.copy(value = 0.0, completed = false, updatedAt = System.currentTimeMillis()))
            }
        } else {
            // Complete it
            val target = habit.targetValue.coerceAtLeast(1.0)
            dao.upsertRecord(
                HabitRecordEntity(
                    habitId = habit.id,
                    dayEpoch = dayEpoch,
                    value = target,
                    completed = true,
                    notes = existing?.notes.orEmpty(),
                    updatedAt = System.currentTimeMillis(),
                )
            )
            onHabitCompleted?.invoke(habit.id)
        }
        changed()
    }

    suspend fun incrementHabit(habit: HabitEntity, dayEpoch: Long, delta: Double = 1.0) {
        val existing = dao.recordsForDay(dayEpoch).firstOrNull { it.habitId == habit.id }
        val curVal = existing?.value ?: 0.0
        val newVal = (curVal + delta).coerceAtLeast(0.0)
        val completed = newVal >= habit.targetValue
        if (newVal == 0.0 && (existing?.notes.isNullOrEmpty())) {
            dao.deleteRecord(habit.id, dayEpoch)
        } else {
            dao.upsertRecord(
                HabitRecordEntity(
                    habitId = habit.id,
                    dayEpoch = dayEpoch,
                    value = newVal,
                    completed = completed,
                    notes = existing?.notes.orEmpty(),
                    updatedAt = System.currentTimeMillis(),
                )
            )
            if (completed) onHabitCompleted?.invoke(habit.id)
        }
        changed()
    }

    suspend fun setHabitValue(habitId: String, dayEpoch: Long, value: Double, notes: String = "") {
        val habit = dao.get(habitId) ?: return
        val completed = value >= habit.targetValue
        if (value == 0.0 && notes.isEmpty()) {
            dao.deleteRecord(habitId, dayEpoch)
        } else {
            dao.upsertRecord(
                HabitRecordEntity(
                    habitId = habitId,
                    dayEpoch = dayEpoch,
                    value = value,
                    completed = completed,
                    notes = notes,
                    updatedAt = System.currentTimeMillis(),
                )
            )
            if (completed) onHabitCompleted?.invoke(habitId)
        }
        changed()
    }

    suspend fun saveHabit(habit: HabitEntity) {
        dao.upsert(habit)
        changed()
    }

    suspend fun archiveHabit(habitId: String, archived: Boolean) {
        val habit = dao.get(habitId) ?: return
        dao.upsert(habit.copy(archived = archived))
        if (archived) onHabitRemoved?.invoke(habitId)
        changed()
    }

    suspend fun deleteHabit(habitId: String) {
        dao.delete(habitId)
        onHabitRemoved?.invoke(habitId)
        changed()
    }

    // ---- Streak & Schedule Helpers -----------------------------------------------------------------

    companion object {
        val HABIT_COLORS = listOf(
            0xFF2E7D32.toInt(), // Green
            0xFF1565C0.toInt(), // Blue
            0xFFE65100.toInt(), // Orange
            0xFF6A1B9A.toInt(), // Purple
            0xFFC2185B.toInt(), // Pink
            0xFF00838F.toInt(), // Teal
            0xFFD84315.toInt(), // Deep orange
            0xFF455A64.toInt(), // Blue gray
            0xFFF9A825.toInt(), // Amber
        )

        val DEFAULT_ICONS = listOf(
            "✓", "💧", "🏃", "📚", "🧘", "🥗", "💊", "✍️",
            "🛌", "🚶", "🎯", "⭐", "🏋️", "🍎", "☕", "🧠",
            "🧹", "🚲", "🎨", "🎵", "💰", "☀️", "🚭", "❤️"
        )

        /** Checks if a habit is scheduled on [dayEpoch]. */
        fun isScheduledOn(habit: HabitEntity, dayEpoch: Long): Boolean {
            return when (habit.frequencyType) {
                FrequencyType.EVERY_DAY -> true
                FrequencyType.SPECIFIC_DAYS -> {
                    val dayOfWeek = LocalDate.ofEpochDay(dayEpoch).dayOfWeek.value // 1 (Mon) .. 7 (Sun)
                    val mask = 1 shl (dayOfWeek - 1)
                    (habit.daysOfWeek and mask) != 0
                }
                FrequencyType.DAYS_PER_WEEK -> true // Flexible: user can do it any day
                else -> true
            }
        }

        /**
         * Calculates (currentStreak, bestStreak) in days for [habit] given all its records.
         */
        fun calculateStreaks(habit: HabitEntity, records: List<HabitRecordEntity>, todayEpoch: Long): Pair<Int, Int> {
            val completedDays = records.filter { it.completed }.map { it.dayEpoch }.toHashSet()
            if (completedDays.isEmpty()) return 0 to 0

            // Current streak calculation:
            // Check backwards starting from today (or yesterday if today is not completed yet)
            val todayScheduled = isScheduledOn(habit, todayEpoch)
            val todayDone = todayEpoch in completedDays

            var checkDay = if (todayDone || !todayScheduled) {
                // If today is done or today is not a scheduled day, start checking from today
                todayEpoch
            } else {
                // Today is scheduled but not done yet: check if streak was intact up to yesterday
                todayEpoch - 1
            }

            var currentStreak = 0
            // Walk back up to 365 days
            for (offset in 0..365) {
                val d = checkDay - offset
                if (!isScheduledOn(habit, d)) continue // Skip non-scheduled days without breaking streak

                if (d in completedDays) {
                    currentStreak++
                } else {
                    // Missed a scheduled day
                    break
                }
            }

            // Longest (best) streak calculation across all completed records
            var bestStreak = 0
            var runningStreak = 0
            val sortedCompleted = completedDays.sorted()
            if (sortedCompleted.isNotEmpty()) {
                val minDay = sortedCompleted.first()
                val maxDay = maxOf(todayEpoch, sortedCompleted.last())
                for (d in minDay..maxDay) {
                    if (!isScheduledOn(habit, d)) continue
                    if (d in completedDays) {
                        runningStreak++
                        if (runningStreak > bestStreak) bestStreak = runningStreak
                    } else {
                        runningStreak = 0
                    }
                }
            }

            bestStreak = maxOf(bestStreak, currentStreak)
            return currentStreak to bestStreak
        }

        /** Calculates completion rate over the last [windowDays] scheduled days. */
        fun calculateCompletionRate(habit: HabitEntity, records: List<HabitRecordEntity>, todayEpoch: Long, windowDays: Int = 30): Float {
            val completedDays = records.filter { it.completed }.map { it.dayEpoch }.toHashSet()
            var scheduledCount = 0
            var completedCount = 0

            for (i in 0 until windowDays) {
                val d = todayEpoch - i
                if (isScheduledOn(habit, d)) {
                    scheduledCount++
                    if (d in completedDays) completedCount++
                }
            }

            return if (scheduledCount > 0) completedCount.toFloat() / scheduledCount else 0f
        }
    }
}
