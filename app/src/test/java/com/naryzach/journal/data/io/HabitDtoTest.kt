package com.naryzach.journal.data.io

import kotlinx.serialization.builtins.ListSerializer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HabitDtoTest {
    private val list = ListSerializer(HabitDto.serializer())

    @Test fun a_journal_linked_habit_survives_a_backup_round_trip() {
        val habit = HabitDto(id = "h1", name = "Words", type = 1, targetValue = 300.0, unit = "words", journalLinked = true)
        val back = Archive.json.decodeFromString(list, Archive.json.encodeToString(list, listOf(habit)))
        assertEquals(habit, back.single())
        assertTrue(back.single().journalLinked)
    }

    @Test fun a_backup_made_before_the_link_existed_reads_as_not_linked() {
        val old = """[{"id":"h1","name":"Meditate","color":-14500000,"icon":"x","type":0,"targetValue":1.0,"unit":"","frequencyType":0,"daysOfWeek":127,"targetDaysPerWeek":7,"archived":false,"sortOrder":0,"createdAt":1700000000000}]"""
        val habit = Archive.json.decodeFromString(list, old).single()
        assertFalse(habit.journalLinked)
        assertEquals("Meditate", habit.name)
    }
}
