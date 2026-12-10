package com.naryzach.journal.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

class DiariumImportTest {
    @Test fun ticks_become_the_wall_clock_date_and_time() {
        val t = DiariumImport.localDateTime(635752430792095661L)
        assertEquals(LocalDateTime.of(2015, 8, 15, 13, 44, 39, 209_566_100), t)
        assertEquals(LocalDateTime.of(1970, 1, 1, 0, 0), DiariumImport.localDateTime(621_355_968_000_000_000L))
        // the same wall clock time lands on a different instant in a different zone, and is never shifted in the local one
        val la = DiariumImport.createdAt(635752430792095661L, ZoneId.of("America/Los_Angeles"))
        val utc = DiariumImport.createdAt(635752430792095661L, ZoneId.of("UTC"))
        assertEquals(7 * 3_600_000L, la - utc)
    }

    @Test fun ids_are_stable_and_the_sqlite_header_is_recognized() {
        assertEquals("diarium-635752430792095661", DiariumImport.entryId(635752430792095661L))
        assertTrue(DiariumImport.isSqlite("SQLite format 3\u0000abc".toByteArray()))
        assertFalse(DiariumImport.isSqlite("PK\u0003\u0004".toByteArray()))
        assertFalse(DiariumImport.isSqlite(ByteArray(3)))
    }

    @Test fun media_kinds_ratings_and_locations() {
        assertEquals(DiariumMediaKind.PHOTO, DiariumImport.mediaKind(".jpg"))
        assertEquals(DiariumMediaKind.PHOTO, DiariumImport.mediaKind("PNG"))
        assertEquals(DiariumMediaKind.AUDIO, DiariumImport.mediaKind(".m4a"))
        assertEquals(DiariumMediaKind.OTHER, DiariumImport.mediaKind(".pdf"))
        assertEquals(0, DiariumImport.mood(0)); assertEquals(4, DiariumImport.mood(4)); assertEquals(0, DiariumImport.mood(-2)); assertEquals(0, DiariumImport.mood(9))
        assertFalse(DiariumImport.hasLocation(0.0, 0.0))
        assertTrue(DiariumImport.hasLocation(47.6, -122.3))
        assertFalse(DiariumImport.hasLocation(200.0, 10.0))
    }

    @Test fun people_and_tags_get_the_usual_tag_form() {
        assertEquals("elizabeth-ashley-jennings", DiariumImport.tag("Elizabeth Ashley Jennings"))
        assertEquals("frompaper", DiariumImport.tag("FromPaper"))
        assertEquals("callie-o'brien", DiariumImport.tag("Callie O'Brien"))
        assertEquals("", DiariumImport.tag("  "))
    }

    // ---- HTML to Markdown ----------------------------------------------------------------------------------

    private fun md(html: String) = HtmlToMarkdown.convert(html)

    @Test fun every_paragraph_is_a_line_and_an_empty_one_is_a_blank_line() {
        assertEquals("one\ntwo", md("<p>one</p><p>two</p>"))
        assertEquals("one\n\ntwo", md("<p>one</p><p> </p><p>two</p>"))
        assertEquals("one\n\ntwo", md("<p>one </p><p></p><p>two</p>"))
        assertEquals("", md("<p></p>"))
        assertEquals("", md("   "))
    }

    @Test fun long_runs_of_blank_lines_are_capped_and_the_ends_trimmed() {
        assertEquals("a\n\n\nb", md("<p></p><p>a</p><p></p><p></p><p></p><p></p><p>b</p><p></p>"))
    }

    @Test fun entities_are_decoded() {
        assertEquals("Tom & Jerry <3 \"quotes\" it's", md("<p>Tom &amp; Jerry &lt;3 &quot;quotes&quot; it&#39;s</p>"))
        assertEquals("a b", md("<p>a&nbsp;b</p>"))
        assertEquals("é 😀", md("<p>&#xE9; &#128512;</p>"))
        assertEquals("&unknown;", md("<p>&unknown;</p>"))
    }

    @Test fun characters_that_would_format_are_escaped_and_read_back_as_typed() {
        val texts = listOf("2*3*4 and *stars*", "_under_ and snake_case", "use `code` here", "~~not struck~~", "[not](a link)", "back\\slash", "# not a heading", "> not a quote", "- not a bullet", "1. not a list", "--- not a rule", "***", "+ plus")
        for (t in texts) {
            val back = md("<p>" + t.replace("&", "&amp;").replace("<", "&lt;") + "</p>")
            val shown = Md.parse(back).joinToString("\n") { b -> Md.inline(b.text).joinToString("") { it.text } }
            assertEquals("round trip of: $t (markdown was: $back)", t, shown)
            assertTrue("no block formatting for: $t", Md.parse(back).single().type == BlockType.PARAGRAPH)
        }
    }

    @Test fun plain_numbers_and_dashes_are_left_alone() {
        assertEquals("3 cats", md("<p>3 cats</p>"))
        assertEquals("-5 degrees", md("<p>-5 degrees</p>"))
        assertEquals("2024.", md("<p>2024.</p>").replace("\\", ""))
    }

    @Test fun web_addresses_keep_their_underscores_and_stay_links() {
        val out = md("<p>see https://example.com/a_b_c*d now</p>")
        assertEquals("see https://example.com/a_b_c*d now", out)
        assertEquals("https://example.com/a_b_c*d", Md.inline(out).first { it.link != null }.link)
    }

    @Test fun bold_italic_and_strike_keep_their_whitespace_outside_the_markers() {
        assertEquals("a **bold** b", md("<p>a <strong>bold </strong>b</p>"))
        assertEquals("a *it* b", md("<p>a<em> it</em> b</p>"))
        assertEquals("**_both_**", md("<p><b><i>both</i></b></p>"))
        assertEquals("~~gone~~", md("<p><s>gone</s></p>"))
        assertEquals("`x`", md("<p><code>x</code></p>"))
        assertEquals("", md("<p><b>  </b></p>"))
        val spans = Md.inline(md("<p>a <strong>bold </strong>b</p>"))
        assertTrue(spans.any { it.bold && it.text == "bold" })
    }

    @Test fun links_and_headings_and_quotes() {
        assertEquals("[site](https://example.com/a%20b)", md("<p><a href=\"https://example.com/a b\">site</a></p>"))
        assertEquals("[x](https://e.com/a%28b%29)", md("<a href='https://e.com/a(b)'>x</a>"))
        assertEquals("just text", md("<p><a>just text</a></p>"))
        assertEquals("## Title\nbody", md("<h2>Title</h2><p>body</p>"))
        assertEquals("> quoted\n> more", md("<blockquote><p>quoted</p><p>more</p></blockquote>"))
        assertEquals("a\n---\nb", md("<p>a</p><hr><p>b</p>"))
    }

    @Test fun lists_numbered_and_nested() {
        assertEquals("- one\n- two", md("<ul><li>one</li><li>two</li></ul>"))
        assertEquals("1. one\n2. two", md("<ol><li><p>one</p></li><li>two</li></ol>"))
        assertEquals("- a\n  - b\n- c", md("<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>"))
        val blocks = Md.parse(md("<ul><li>a<ul><li>b</li></ul></li></ul>"))
        assertEquals(listOf(0, 1), blocks.map { it.level })
    }

    @Test fun line_breaks() {
        assertEquals("a\nb", md("<p>a<br>b</p>"))
        assertEquals("a", md("<p>a<br></p>"))
        assertEquals("a\n\nb", md("<p>a</p><p><br></p><p>b</p>"))
    }

    @Test fun scripts_comments_and_unknown_tags_do_not_leak() {
        assertEquals("hi there", md("<!-- c --><style>p{color:red}</style><p>hi <span class=\"x\">there</span></p><script>alert(1)</script>"))
        assertEquals("a < b", md("<p>a &lt; b</p>"))
    }

    @Test fun text_without_any_tags_keeps_its_lines() {
        assertEquals("one\ntwo\n\nthree", md("one\ntwo\n\nthree"))
        assertEquals("Tom & Jerry", md("Tom &amp; Jerry"))
    }

    @Test fun the_diarium_templates_convert_cleanly() {
        val t = md("<p>☑️ Things done: </p><p> </p><p>🍽️ Food: </p><p> </p><p>🙏 Thankful for: </p><p></p>")
        assertEquals("☑️ Things done:\n\n🍽️ Food:\n\n🙏 Thankful for:", t)
        assertEquals("• Breakfast\n\n• Lunch", md("<p>• Breakfast </p><p> </p><p>• Lunch </p><p></p>"))
    }

    @Test fun parse_actual_downloads_diary_file() {
        val file = java.io.File("C:/Users/ryang/Downloads/Diarium_20261014.diary")
        if (!file.exists()) return
        val conn = java.sql.DriverManager.getConnection("jdbc:sqlite:${file.absolutePath}")
        conn.use { c ->
            val rs = c.createStatement().executeQuery("SELECT DiaryEntryId, Heading, Text, Rating, Latitude, Longitude FROM Entries")
            var count = 0
            while (rs.next()) {
                count++
                val ticks = rs.getLong(1)
                val heading = rs.getString(2).orEmpty()
                val html = rs.getString(3).orEmpty()
                val rating = rs.getInt(4)
                val lat = rs.getDouble(5)
                val lon = rs.getDouble(6)

                val id = DiariumImport.entryId(ticks)
                assertTrue(id.startsWith("diarium-"))
                val created = DiariumImport.createdAt(ticks, java.time.ZoneId.systemDefault())
                assertTrue(created > 0)
                val body = DiariumImport.body(html)
                // parse through Markdown parser to ensure valid output
                val blocks = Md.parse(body)
                assertTrue(blocks.isNotEmpty() || (heading.isEmpty() && html.isEmpty()))
                val mood = DiariumImport.mood(rating)
                val hasLoc = DiariumImport.hasLocation(lat, lon)
            }
            assertEquals(322, count)

            // Test all media items
            val mediaRs = c.createStatement().executeQuery("SELECT DiaryMediaId, FileEnding, DiaryEntryId, Data FROM Media")
            var mediaCount = 0
            while (mediaRs.next()) {
                mediaCount++
                val ending = mediaRs.getString(2)
                val kind = DiariumImport.mediaKind(ending)
                assertEquals(DiariumMediaKind.PHOTO, kind)
                val bytes = mediaRs.getBytes(4)
                assertTrue(bytes != null && bytes.isNotEmpty())
            }
            assertEquals(189, mediaCount)

            // Test all tags
            val tagRs = c.createStatement().executeQuery("SELECT DiaryTagId, Value, Type FROM Tags")
            var tagCount = 0
            while (tagRs.next()) {
                tagCount++
                val valStr = tagRs.getString(2)
                val norm = DiariumImport.tag(valStr)
                assertTrue(norm.isNotEmpty())
            }
            assertEquals(48, tagCount)

            // Test templates
            val tplRs = c.createStatement().executeQuery("SELECT TemplateId, Name, Heading, Text, Tags FROM Templates")
            var tplCount = 0
            while (tplRs.next()) {
                tplCount++
                val name = tplRs.getString(2)
                val heading = tplRs.getString(3)
                val text = tplRs.getString(4)
                val tBody = DiariumImport.body(text)
                assertTrue(tBody.isNotEmpty())
            }
            assertEquals(3, tplCount)
        }
    }
}

