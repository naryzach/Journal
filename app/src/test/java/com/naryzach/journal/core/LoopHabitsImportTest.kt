package com.naryzach.journal.core

import com.naryzach.journal.data.HabitRepository
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.sql.DriverManager

class LoopHabitsImportTest {

    @Test
    fun chooseIcon_identifies_popular_habits() {
        assertEquals("🦉", LoopHabitsImport.chooseIcon("Duolingo"))
        assertEquals("🎸", LoopHabitsImport.chooseIcon("Guitar"))
        assertEquals("🗂️", LoopHabitsImport.chooseIcon("Anki"))
        assertEquals("✍️", LoopHabitsImport.chooseIcon("Journal"))
        assertEquals("🧘", LoopHabitsImport.chooseIcon("Meditate"))
        assertEquals("☀️", LoopHabitsImport.chooseIcon("Wake up"))
        assertEquals("🍎", LoopHabitsImport.chooseIcon("Snacks"))
        assertEquals("💧", LoopHabitsImport.chooseIcon("Drink water"))
        assertEquals("🏃", LoopHabitsImport.chooseIcon("Jogging"))
        assertEquals("📚", LoopHabitsImport.chooseIcon("Read a book"))
        assertEquals("✓", LoopHabitsImport.chooseIcon("Something completely unlisted"))
    }

    @Test
    fun habitId_creates_stable_identifiers() {
        assertEquals("loop-abc-123", LoopHabitsImport.habitId("abc-123", 2))
        assertEquals("loop-id-42", LoopHabitsImport.habitId(null, 42))
        assertEquals("loop-id-42", LoopHabitsImport.habitId("  ", 42))
    }

    @Test
    fun reminderTime_formats_properly() {
        assertEquals("06:30", LoopHabitsImport.reminderTime(6, 30))
        assertEquals("19:00", LoopHabitsImport.reminderTime(19, 0))
        assertEquals("00:05", LoopHabitsImport.reminderTime(0, 5))
        assertNull(LoopHabitsImport.reminderTime(null, 0))
        assertNull(LoopHabitsImport.reminderTime(10, null))
        assertNull(LoopHabitsImport.reminderTime(-1, 0))
    }

    @Test
    fun frequencyConfig_handles_loop_frequencies() {
        val daily = LoopHabitsImport.frequencyConfig(1, 1, 127)
        assertEquals(FrequencyType.EVERY_DAY, daily.frequencyType)
        assertEquals(127, daily.daysOfWeek)
        assertEquals(7, daily.targetDaysPerWeek)

        val specific = LoopHabitsImport.frequencyConfig(1, 1, 3) // Mon + Tue
        assertEquals(FrequencyType.SPECIFIC_DAYS, specific.frequencyType)
        assertEquals(3, specific.daysOfWeek)
        assertEquals(2, specific.targetDaysPerWeek)

        val weekly = LoopHabitsImport.frequencyConfig(3, 7, 127)
        assertEquals(FrequencyType.DAYS_PER_WEEK, weekly.frequencyType)
        assertEquals(3, weekly.targetDaysPerWeek)
    }

    @Test
    fun dayEpoch_converts_utc_midnight_timestamps() {
        assertEquals(19720L, LoopHabitsImport.dayEpoch(1703808000000L))
        val day = LoopHabitsImport.dayEpoch(System.currentTimeMillis())
        assertTrue(day > 19000L)
    }

    @Test
    fun parse_actual_downloads_loop_backup() {
        val file = File("C:/Users/ryang/Downloads/Loop Habits Backup 2026-10-15 114943.db")
        if (!file.exists()) return

        DriverManager.getConnection("jdbc:sqlite:${file.absolutePath}").use { conn ->
            // Verify Habits table
            val habitStmt = conn.createStatement()
            val habitRs = habitStmt.executeQuery(
                """
                SELECT id, name, description, color, freq_num, freq_den, reminder_days,
                       reminder_hour, reminder_min, type, target_value, unit, position, archived, uuid, question
                FROM Habits ORDER BY position, id
                """.trimIndent()
            )

            val parsedHabits = mutableListOf<String>()
            var ankiTarget = 0.0
            var ankiUnit = ""
            var medTarget = 0.0
            var medUnit = ""

            while (habitRs.next()) {
                val id = habitRs.getLong("id")
                val name = habitRs.getString("name")
                val desc = habitRs.getString("description").orEmpty()
                val q = habitRs.getString("question").orEmpty()
                val loopType = habitRs.getInt("type")
                val targetVal = habitRs.getDouble("target_value")
                val unit = habitRs.getString("unit").orEmpty()
                val uuid = habitRs.getString("uuid")

                parsedHabits.add(name)
                val icon = LoopHabitsImport.chooseIcon(name)
                val habitId = LoopHabitsImport.habitId(uuid, id)
                assertTrue(habitId.startsWith("loop-"))
                assertTrue(icon.isNotEmpty())

                if (name == "Anki") {
                    ankiTarget = targetVal
                    ankiUnit = unit
                    assertEquals(HabitType.NUMERIC, LoopHabitsImport.habitType(loopType))
                }
                if (name == "Meditate") {
                    medTarget = targetVal
                    medUnit = unit
                    assertEquals(HabitType.NUMERIC, LoopHabitsImport.habitType(loopType))
                }
            }

            assertEquals(7, parsedHabits.size)
            assertTrue("Duolingo" in parsedHabits)
            assertTrue("Guitar" in parsedHabits)
            assertTrue("Anki" in parsedHabits)
            assertTrue("Journal" in parsedHabits)
            assertTrue("Meditate" in parsedHabits)
            assertTrue("Wake up" in parsedHabits)
            assertTrue("Snacks" in parsedHabits)

            assertEquals(100.0, ankiTarget, 0.001)
            assertEquals("Cards", ankiUnit)
            assertEquals(5.0, medTarget, 0.001)
            assertEquals("Minutes", medUnit)

            // Verify Repetitions table
            val repStmt = conn.createStatement()
            val repRs = repStmt.executeQuery("SELECT habit, timestamp, value, notes FROM Repetitions")
            var completedCount = 0
            var totalCount = 0

            while (repRs.next()) {
                totalCount++
                val value = repRs.getInt("value")
                val ts = repRs.getLong("timestamp")
                val day = LoopHabitsImport.dayEpoch(ts)
                assertTrue(day > 18000L)

                if (value > 0) completedCount++
            }

            assertTrue(totalCount >= 2000)
            assertEquals(2012, completedCount)
        }
    }
}
