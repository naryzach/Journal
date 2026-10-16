package com.naryzach.journal.core

import com.naryzach.journal.data.HabitRepository
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitType

object LoopHabitsImport {

    fun chooseIcon(name: String): String {
        val n = name.lowercase()
        return when {
            "duolingo" in n || "language" in n || "vocab" in n -> "🦉"
            "guitar" in n || "music" in n || "piano" in n || "instrument" in n || "song" in n -> "🎸"
            "anki" in n || "flashcard" in n || "study" in n || "learn" in n -> "🗂️"
            "journal" in n || "write" in n || "diary" in n || "log" in n -> "✍️"
            "meditate" in n || "mindful" in n || "zen" in n || "breathe" in n || "calm" in n -> "🧘"
            "wake" in n || "morning" in n || "sun" in n || "rise" in n -> "☀️"
            "snack" in n || "food" in n || "eat" in n || "diet" in n || "meal" in n || "fast" in n -> "🍎"
            "water" in n || "drink" in n || "hydrate" in n -> "💧"
            "run" in n || "walk" in n || "jog" in n || "steps" in n || "hike" in n -> "🏃"
            "book" in n || "read" in n || "pages" in n -> "📚"
            "sleep" in n || "bed" in n || "rest" in n || "nap" in n -> "🛌"
            "workout" in n || "gym" in n || "exercise" in n || "lift" in n || "fitness" in n || "pushup" in n -> "🏋️"
            "clean" in n || "tidy" in n || "chore" in n || "dishes" in n || "laundry" in n -> "🧹"
            "pill" in n || "med" in n || "vitamin" in n || "supplement" in n -> "💊"
            "code" in n || "program" in n || "dev" in n || "software" in n -> "💻"
            "save" in n || "money" in n || "budget" in n || "invest" in n -> "💰"
            "teeth" in n || "brush" in n || "floss" in n -> "🪥"
            "dog" in n || "cat" in n || "pet" in n -> "🐕"
            "stretch" in n || "yoga" in n || "mobility" in n -> "🤸"
            "call" in n || "family" in n || "friends" in n -> "📞"
            else -> "✓"
        }
    }

    fun chooseColor(loopColorIndex: Int): Int {
        val palette = HabitRepository.HABIT_COLORS
        return palette[Math.floorMod(loopColorIndex, palette.size)]
    }

    /** Stable habit id derived from Loop's UUID or numeric id. */
    fun habitId(uuid: String?, id: Long): String {
        val cleanUuid = uuid?.trim()?.takeIf { it.isNotEmpty() }
        return if (cleanUuid != null) "loop-$cleanUuid" else "loop-id-$id"
    }

    fun habitType(loopType: Int): Int =
        if (loopType == 1) HabitType.NUMERIC else HabitType.YES_NO

    fun reminderTime(hour: Int?, min: Int?): String? {
        if (hour == null || min == null || hour !in 0..23 || min !in 0..59) return null
        return "%02d:%02d".format(hour, min)
    }

    data class FrequencyConfig(
        val frequencyType: Int,
        val daysOfWeek: Int,
        val targetDaysPerWeek: Int,
    )

    fun frequencyConfig(freqNum: Int, freqDen: Int, reminderDays: Int): FrequencyConfig {
        return when {
            freqDen == 7 -> FrequencyConfig(
                frequencyType = FrequencyType.DAYS_PER_WEEK,
                daysOfWeek = if (reminderDays in 1..127) reminderDays else 127,
                targetDaysPerWeek = freqNum.coerceIn(1, 7),
            )
            reminderDays in 1..126 -> FrequencyConfig(
                frequencyType = FrequencyType.SPECIFIC_DAYS,
                daysOfWeek = reminderDays,
                targetDaysPerWeek = Integer.bitCount(reminderDays).coerceIn(1, 7),
            )
            else -> FrequencyConfig(
                frequencyType = FrequencyType.EVERY_DAY,
                daysOfWeek = 127,
                targetDaysPerWeek = 7,
            )
        }
    }

    /** Milliseconds UTC timestamp to day epoch. */
    fun dayEpoch(timestampMillis: Long): Long = Math.floorDiv(timestampMillis, 86_400_000L)
}
