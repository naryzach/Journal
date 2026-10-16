package com.naryzach.journal.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.ZoneId
import java.time.ZonedDateTime

class InterchangeTest {
    private val zone = ZoneId.of("America/Los_Angeles")
    private val created = ZonedDateTime.of(2026, 10, 12, 8, 15, 0, 0, zone).toInstant().toEpochMilli()

    private fun entry(title: String = "A good day", body: String = "Went **outside**.\n- [ ] call mom") = ExportEntry(
        id = "id-1", title = title, body = body, createdAt = created, zoneId = zone.id, journal = "Personal", tags = listOf("walk", "family"),
        mood = 4, starred = true, place = "Seattle, Washington", weather = "Rain, 54°F",
        photos = listOf(ExportMedia("p1.jpg", "p1.jpg")), audio = listOf(ExportMedia("a1.m4a", "a1.m4a")),
    )

    @Test fun markdown_export_has_front_matter_title_body_and_media() {
        val md = MarkdownExport.render(entry())
        assertTrue(md.startsWith("---\ntitle: \"A good day\"\n"))
        assertTrue(md.contains("tags: [walk, family]"))
        assertTrue(md.contains("mood: 4"))
        assertTrue(md.contains("# A good day"))
        assertTrue(md.contains("![](attachments/p1.jpg)"))
        assertTrue(md.contains("[Voice note](attachments/a1.m4a)"))
    }

    @Test fun markdown_file_names_sort_by_date_and_are_safe() {
        assertEquals("2026-10-12-0815-a-good-day.md", MarkdownExport.fileName(entry()))
        assertEquals("2026-10-12-0815-went-outside.md", MarkdownExport.fileName(entry(title = "")))
        val odd = MarkdownExport.fileName(entry(title = "What?! / \\ : <tricky> \"name\""))
        assertFalse(odd.any { it in "/\\:?<>\"" })
    }

    @Test fun our_own_export_reads_back() {
        val md = MarkdownExport.render(entry(), withMedia = false)
        val n = NoteImport.parse("2026-10-12-0815-a-good-day.md", md, lastModified = 1)
        assertEquals("A good day", n.title)
        assertEquals("Went **outside**.\n- [ ] call mom", n.body)
        assertEquals(created, n.createdAt)
        assertEquals(listOf("walk", "family"), n.tags)
        assertEquals(4, n.mood)
        assertTrue(n.starred)
        assertEquals("Personal", n.journal)
        assertEquals("Seattle, Washington", n.place)
        assertEquals("Rain, 54°F", n.weather)
        assertEquals("id-1", n.id)
        assertEquals(zone.id, n.zoneId)
    }

    @Test fun a_plain_note_uses_its_heading_and_file_date() {
        val n = NoteImport.parse("2024-03-09-notes.md", "# Spring walk\n\nBirds everywhere.", lastModified = 5)
        assertEquals("Spring walk", n.title)
        assertEquals("Birds everywhere.", n.body)
        val expected = java.time.LocalDateTime.of(2024, 3, 9, 12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        assertEquals(expected, n.createdAt)
    }

    @Test fun an_undated_untitled_file_falls_back_to_its_name_and_modified_time() {
        val n = NoteImport.parse("folder/my_trip notes.txt", "just text", lastModified = 777)
        assertEquals("my trip notes", n.title)
        assertEquals(777L, n.createdAt)
        assertEquals("just text", n.body)
    }

    @Test fun front_matter_variants_are_understood() {
        val text = "---\ntitle: 'Quoted'\ndate: 2025-01-02T03:04:05Z\ntags:\n  - one\n  - Two Words\nfavorite: true\n---\nBody"
        val n = NoteImport.parse("x.md", text, 0)
        assertEquals("Quoted", n.title)
        assertEquals(java.time.Instant.parse("2025-01-02T03:04:05Z").toEpochMilli(), n.createdAt)
        assertEquals(listOf("one", "two-words"), n.tags)
        assertTrue(n.starred)
        assertEquals("Body", n.body)
    }

    @Test fun media_links_are_found_and_web_links_are_not() {
        val refs = NoteImport.mediaRefs("![pic](attachments/a.jpg) text [song](audio/s.m4a) [site](https://x.com/a.png) [doc](notes.md)")
        assertEquals(listOf("attachments/a.jpg", "audio/s.m4a"), refs.map { it.path })
        assertTrue(refs[0].isImage)
        assertFalse(refs[1].isImage)
    }

    @Test fun stable_ids_repeat() {
        assertEquals(NoteImport.stableId("n-", "a", 1L), NoteImport.stableId("n-", "a", 1L))
        assertFalse(NoteImport.stableId("n-", "a", 1L) == NoteImport.stableId("n-", "a", 2L))
    }

    @Test fun plain_text_export() {
        val t = TextExport.render(entry())
        assertTrue(t.startsWith("Monday, October 12, 2026 at 8:15 AM"))
        assertTrue(t.contains("Seattle, Washington"))
        assertTrue(t.contains("Went outside."))
        assertTrue(t.contains("☐ call mom"))
        assertTrue(t.contains("#walk #family"))
        assertTrue(t.contains("Mood: Good"))
        assertFalse(t.contains("**"))
    }
}

class DayOneImportTest {
    private val sample = """
    {"metadata":{"version":"1.0"},"entries":[
      {"uuid":"AB12CD34","creationDate":"2021-03-05T17:30:00Z","modifiedDate":"2021-03-06T08:00:00Z","timeZone":"America/Los_Angeles",
       "text":"# Hike day\n\n![](dayone-moment://FEED01)\n\nWe walked up the ridge\\.\n\nIt was \\*great\\*\\.",
       "tags":["Outdoors","hiking trip"],"starred":true,
       "location":{"placeName":"Rattlesnake Ledge","localityName":"North Bend","latitude":47.43,"longitude":-121.77},
       "weather":{"conditionsDescription":"Partly Cloudy","temperatureCelsius":11.6},
       "photos":[{"identifier":"FEED01","md5":"abc123","type":"jpeg"}]},
      {"uuid":"EF56","creationDate":"2021-03-07T01:00:00.000+0000","text":"Just a line","audios":[{"identifier":"AU1","md5":"def456","format":"m4a","duration":12.5}]},
      {"uuid":"BAD","text":"no date"}
    ]}
    """.trimIndent()

    @Test fun recognises_day_one_json() {
        assertTrue(DayOneImport.looksLikeDayOne(sample))
        assertFalse(DayOneImport.looksLikeDayOne("{\"hello\": 1}"))
    }

    @Test fun reads_entries_and_skips_broken_ones() {
        val list = DayOneImport.parse(sample)
        assertEquals(2, list.size)
        val e = list[0]
        assertEquals("ab12cd34", e.uuid)
        assertEquals("Hike day", e.title)
        assertEquals("We walked up the ridge.\n\nIt was *great*.", e.body)
        assertEquals(listOf("outdoors", "hiking-trip"), e.tags)
        assertTrue(e.starred)
        assertEquals("Rattlesnake Ledge, North Bend", e.place)
        assertEquals(47.43, e.latitude!!, 0.0001)
        assertEquals("Partly Cloudy, 12°C", e.weather)
        assertEquals("America/Los_Angeles", e.zoneId)
        assertEquals(java.time.Instant.parse("2021-03-05T17:30:00Z").toEpochMilli(), e.createdAt)
        assertEquals(java.time.Instant.parse("2021-03-06T08:00:00Z").toEpochMilli(), e.modifiedAt)
        assertEquals("abc123", e.photos.single().md5)
        assertEquals("jpeg", e.photos.single().extension)
    }

    @Test fun audio_entries_keep_their_duration() {
        val e = DayOneImport.parse(sample)[1]
        assertEquals("Just a line", e.body)
        assertEquals("", e.title)
        assertEquals(12_500L, e.audios.single().durationMs)
        assertNotNull(e.createdAt)
    }
}

class PromptsAndTagsTest {
    @Test fun the_prompt_of_the_day_is_stable_and_cycles() {
        assertEquals(Prompts.forDay(20_000), Prompts.forDay(20_000))
        assertEquals(Prompts.forDay(5), Prompts.forDay(5L + Prompts.all.size))
        assertTrue(Prompts.all.distinct().size == Prompts.all.size)
        assertTrue(Prompts.all.size >= 60)
    }

    @Test fun random_prompt_avoids_the_current_one() {
        val current = Prompts.all[0]
        repeat(50) { assertFalse(Prompts.random(current) == current) }
    }

    @Test fun tag_names_are_normalised() {
        assertEquals("good-day", TagNames.normalize("  #Good Day  "))
        assertEquals("", TagNames.normalize("#"))
        assertEquals(listOf("a", "b-c"), TagNames.parse("A, #b c; a\n"))
        assertEquals(40, TagNames.normalize("x".repeat(80)).length)
    }

    @Test fun template_variables_are_filled() {
        val at = java.time.LocalDateTime.of(2026, 10, 12, 8, 5)
        val out = Templates.fill("{weekday} {date} {time} {year}", at, java.util.Locale.US)
        assertEquals("Monday Oct 12, 2026 8:05 AM 2026", out)
    }
}

class WeatherTest {
    @Test fun parses_an_open_meteo_answer() {
        val body = """{"latitude":47.6,"current":{"time":"2026-10-12T08:00","temperature_2m":12.0,"weather_code":61}}"""
        assertEquals("Light rain, 54°F", Weather.parse(body, fahrenheit = true))
        assertEquals("Light rain, 12°C", Weather.parse(body, fahrenheit = false))
    }

    @Test fun bad_answers_give_null() {
        assertEquals(null, Weather.parse("{}", true))
        assertEquals(null, Weather.parse("not json", true))
        assertEquals(null, Weather.parse("""{"current":{"weather_code":1}}""", true))
    }

    @Test fun codes_have_names() {
        assertEquals("Clear", Weather.describe(0))
        assertEquals("Thunderstorm", Weather.describe(95))
        assertTrue(Weather.usesFahrenheit("US"))
        assertFalse(Weather.usesFahrenheit("GB"))
    }
}
