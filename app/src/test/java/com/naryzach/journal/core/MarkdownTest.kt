package com.naryzach.journal.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MarkdownTest {
    @Test fun blocks_are_recognised() {
        val md = "# Title\nplain line\n- bullet\n  - nested\n1. first\n- [ ] todo\n- [x] done\n> quoted\n---\n\n```\ncode here\n```"
        val b = Md.parse(md)
        assertEquals(
            listOf(BlockType.HEADING, BlockType.PARAGRAPH, BlockType.BULLET, BlockType.BULLET, BlockType.NUMBERED, BlockType.TASK, BlockType.TASK, BlockType.QUOTE, BlockType.RULE, BlockType.BLANK, BlockType.CODE),
            b.map { it.type },
        )
        assertEquals(1, b[0].level)
        assertEquals(1, b[3].level)
        assertFalse(b[5].checked)
        assertTrue(b[6].checked)
        assertEquals("code here", b.last().text)
    }

    @Test fun task_lines_remember_their_source_line() {
        val b = Md.parse("a\nb\n- [ ] c")
        assertEquals(2, b.last().line)
    }

    @Test fun inline_styles() {
        val s = Md.inline("plain **bold** and *italic* and ~~gone~~ and `code`")
        assertEquals("plain bold and italic and gone and code", s.joinToString("") { it.text })
        assertTrue(s.first { it.text == "bold" }.bold)
        assertTrue(s.first { it.text == "italic" }.italic)
        assertTrue(s.first { it.text == "gone" }.strike)
        assertTrue(s.first { it.text == "code" }.code)
    }

    @Test fun styles_nest() {
        val s = Md.inline("**bold and *both* here**")
        val both = s.first { it.text == "both" }
        assertTrue(both.bold && both.italic)
    }

    @Test fun links() {
        val s = Md.inline("see [the docs](https://example.com/x) or https://example.org/a.")
        assertEquals("https://example.com/x", s.first { it.text == "the docs" }.link)
        assertEquals("https://example.org/a", s.first { it.link == "https://example.org/a" }.text)
        assertEquals(".", s.last().text)
    }

    @Test fun lone_asterisks_and_snake_case_stay_literal() {
        assertEquals("2 * 3 * 4", Md.inline("2 * 3 * 4").joinToString("") { it.text })
        val snake = Md.inline("use my_variable_name here")
        assertEquals("use my_variable_name here", snake.joinToString("") { it.text })
        assertTrue(snake.none { it.italic })
    }

    @Test fun escapes_and_unclosed_markers() {
        assertEquals("*not italic*", Md.inline("\\*not italic\\*").joinToString("") { it.text })
        assertEquals("**oops", Md.inline("**oops").joinToString("") { it.text })
    }

    @Test fun plain_text_strips_markers() {
        assertEquals("Title\nHello world\n• one\n☐ todo", Md.plain("# Title\nHello **world**\n- one\n- [ ] todo"))
    }

    @Test fun word_count_ignores_markup_and_punctuation() {
        assertEquals(0, Md.wordCount(""))
        assertEquals(0, Md.wordCount("   \n  "))
        assertEquals(4, Md.wordCount("# Hello **big** world -- again"))
        assertEquals(3, Md.wordCount("- one\n- two\n- [x] three"))
    }

    @Test fun preview_collapses_lines_and_truncates() {
        assertEquals("a b c", Md.preview("a\nb\n\nc"))
        val p = Md.preview("word ".repeat(100), 30)
        assertTrue(p.length <= 31 && p.endsWith("…"))
    }

    @Test fun first_line_skips_blanks() {
        assertEquals("Hello", Md.firstLine("\n\n## **Hello**\nmore"))
        assertEquals("", Md.firstLine("\n\n"))
    }

    @Test fun toggling_a_task() {
        val md = "intro\n- [ ] one\n  - [x] two"
        assertEquals("intro\n- [x] one\n  - [x] two", Md.toggleTask(md, 1))
        assertEquals("intro\n- [ ] one\n  - [ ] two", Md.toggleTask(md, 2))
        assertEquals(md, Md.toggleTask(md, 0))
        assertEquals(md, Md.toggleTask(md, 99))
    }

    @Test fun hashtags_in_the_body() {
        assertEquals(listOf("walk", "good-day"), Md.hashtags("Went for a #walk. #Good-Day\n# Heading\nissue #123 and a/#nope"))
    }
}

class MdEditTest {
    @Test fun wrap_inserts_a_pair_with_no_selection() {
        val r = MdEdit.wrap("ab", 1, 1, "**")
        assertEquals("a****b", r.text)
        assertEquals(3, r.selStart)
    }

    @Test fun wrap_and_unwrap_a_selection() {
        val on = MdEdit.wrap("say hello now", 4, 9, "**")
        assertEquals("say **hello** now", on.text)
        val off = MdEdit.wrap(on.text, on.selStart, on.selEnd, "**")
        assertEquals("say hello now", off.text)
        // selecting the markers too also unwraps
        assertEquals("say hello now", MdEdit.wrap("say **hello** now", 4, 13, "**").text)
    }

    @Test fun prefix_toggles_a_bullet() {
        val on = MdEdit.prefixLines("one\ntwo", 0, 7, "- ")
        assertEquals("- one\n- two", on.text)
        assertEquals("one\ntwo", MdEdit.prefixLines(on.text, on.selStart, on.selEnd, "- ").text)
    }

    @Test fun prefix_swaps_other_prefixes() {
        assertEquals("> task", MdEdit.prefixLines("- [ ] task", 3, 3, "> ").text)
        assertEquals("- [ ] item", MdEdit.prefixLines("- item", 2, 2, "- [ ] ").text)
        assertEquals("1. a\n2. b", MdEdit.prefixLines("a\nb", 0, 3, "1. ").text)
    }

    @Test fun cursor_stays_put_on_a_single_line() {
        val r = MdEdit.prefixLines("hello", 3, 3, "- ")
        assertEquals("- hello", r.text)
        assertEquals(5, r.selStart)
    }

    @Test fun heading_cycles() {
        var t = "title"
        val seen = ArrayList<String>()
        repeat(4) { t = MdEdit.cycleHeading(t, 2).text; seen.add(t) }
        assertEquals(listOf("# title", "## title", "### title", "title"), seen)
    }

    @Test fun enter_continues_a_bullet() {
        val r = MdEdit.continueList("- first\n", 8)!!
        assertEquals("- first\n- ", r.text)
        assertEquals(10, r.selStart)
    }

    @Test fun enter_numbers_the_next_item_and_unticks_tasks() {
        assertEquals("1. a\n2. ", MdEdit.continueList("1. a\n", 5)!!.text)
        assertEquals("- [x] a\n- [ ] ", MdEdit.continueList("- [x] a\n", 8)!!.text)
        assertEquals("  - a\n  - ", MdEdit.continueList("  - a\n", 6)!!.text)
        assertEquals("> q\n> ", MdEdit.continueList("> q\n", 4)!!.text)
    }

    @Test fun enter_on_an_empty_item_ends_the_list() {
        val r = MdEdit.continueList("- a\n- \n", 7)!!
        assertEquals("- a\n", r.text)
        assertEquals(4, r.selStart)
    }

    @Test fun enter_on_plain_text_does_nothing() {
        assertNull(MdEdit.continueList("hello\n", 6))
        assertNull(MdEdit.continueList("hello", 5))
    }

    @Test fun link_selects_the_empty_target() {
        val r = MdEdit.link("see docs here", 4, 8)
        assertEquals("see [docs]() here", r.text)
        assertEquals(11, r.selStart)
    }
}

class UndoStackTest {
    @Test fun undo_and_redo() {
        val u = UndoStack()
        u.reset("")
        u.push("a"); u.push("ab"); u.push("abc")
        assertEquals("ab", u.undo())
        assertEquals("a", u.undo())
        assertEquals("ab", u.redo())
        u.push("abX") // a new edit drops the redo history
        assertFalse(u.canRedo)
        assertEquals("ab", u.undo())
    }

    @Test fun nothing_to_undo_returns_null_and_duplicates_are_ignored() {
        val u = UndoStack()
        u.reset("x")
        u.push("x")
        assertFalse(u.canUndo)
        assertNull(u.undo())
    }

    @Test fun history_is_bounded() {
        val u = UndoStack(limit = 3)
        u.reset("0")
        (1..10).forEach { u.push("$it") }
        var n = 0
        while (u.undo() != null) n++
        assertEquals(3, n)
    }
}
