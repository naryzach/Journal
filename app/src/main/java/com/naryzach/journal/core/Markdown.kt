package com.naryzach.journal.core

/**
 * A small Markdown dialect for journal entries: headings, **bold**, *italic*, ~~strike~~, `code`, links,
 * bullet / numbered / task lists, quotes, fenced code and rules. Entries are stored as plain Markdown text, so they
 * stay readable in any other app and export cleanly.
 *
 * Every line is its own block (a journal is not a document: Enter means a new line, not "keep typing the same paragraph").
 */
enum class BlockType { PARAGRAPH, HEADING, BULLET, NUMBERED, TASK, QUOTE, CODE, RULE, BLANK }

data class MdBlock(
    val type: BlockType,
    /** The line's text without its block prefix; inline markers (**, *, ...) are still in it. */
    val text: String,
    /** Heading level (1-6) or list nesting depth (0..). */
    val level: Int = 0,
    val number: Int = 0,
    val checked: Boolean = false,
    /** Index of the block's first line in the source, so a task can be toggled in place. */
    val line: Int = 0,
)

data class Span(
    val text: String,
    val bold: Boolean = false,
    val italic: Boolean = false,
    val strike: Boolean = false,
    val code: Boolean = false,
    val link: String? = null,
)

object Md {
    private val heading = Regex("^(#{1,6})\\s+(.*)$")
    private val task = Regex("^(\\s*)[-*+]\\s+\\[([ xX])]\\s?(.*)$")
    private val bullet = Regex("^(\\s*)[-*+]\\s+(.*)$")
    private val numbered = Regex("^(\\s*)(\\d{1,9})[.)]\\s+(.*)$")
    private val quote = Regex("^>\\s?(.*)$")
    private val rule = Regex("^\\s{0,3}([-*_])(\\s*\\1){2,}\\s*$")
    private val url = Regex("https?://[^\\s<>()\\[\\]]+[^\\s<>()\\[\\].,;:!?'\"]")

    fun parse(src: String): List<MdBlock> {
        val out = ArrayList<MdBlock>()
        val lines = src.replace("\r\n", "\n").replace('\r', '\n').split('\n')
        var i = 0
        while (i < lines.size) {
            val raw = lines[i]
            if (raw.trimStart().startsWith("```")) {
                val start = i
                val body = ArrayList<String>()
                i++
                while (i < lines.size && !lines[i].trimStart().startsWith("```")) { body.add(lines[i]); i++ }
                out.add(MdBlock(BlockType.CODE, body.joinToString("\n"), line = start))
                i++ // the closing fence (or the end of the text)
                continue
            }
            out.add(parseLine(raw, i))
            i++
        }
        return out
    }

    private fun parseLine(raw: String, index: Int): MdBlock {
        if (raw.isBlank()) return MdBlock(BlockType.BLANK, "", line = index)
        heading.matchEntire(raw)?.let { return MdBlock(BlockType.HEADING, it.groupValues[2].trim(), level = it.groupValues[1].length, line = index) }
        if (rule.matches(raw)) return MdBlock(BlockType.RULE, "", line = index)
        task.matchEntire(raw)?.let {
            return MdBlock(BlockType.TASK, it.groupValues[3], level = it.groupValues[1].length / 2, checked = it.groupValues[2] != " ", line = index)
        }
        bullet.matchEntire(raw)?.let { return MdBlock(BlockType.BULLET, it.groupValues[2], level = it.groupValues[1].length / 2, line = index) }
        numbered.matchEntire(raw)?.let {
            return MdBlock(BlockType.NUMBERED, it.groupValues[3], level = it.groupValues[1].length / 2, number = it.groupValues[2].toIntOrNull() ?: 1, line = index)
        }
        quote.matchEntire(raw)?.let { return MdBlock(BlockType.QUOTE, it.groupValues[1], line = index) }
        return MdBlock(BlockType.PARAGRAPH, raw, line = index)
    }

    // ---- inline ------------------------------------------------------------------------------

    fun inline(text: String): List<Span> {
        val out = ArrayList<Span>()
        inlineInto(text, Span(""), out)
        // merge neighbours with identical styling
        val merged = ArrayList<Span>()
        for (s in out) {
            val last = merged.lastOrNull()
            if (last != null && last.copy(text = "") == s.copy(text = "")) merged[merged.lastIndex] = last.copy(text = last.text + s.text)
            else if (s.text.isNotEmpty()) merged.add(s)
        }
        return merged
    }

    private fun isWordChar(c: Char) = c.isLetterOrDigit()

    private fun inlineInto(text: String, style: Span, out: MutableList<Span>) {
        val plain = StringBuilder()
        fun flush() {
            if (plain.isNotEmpty()) { out.add(style.copy(text = plain.toString())); plain.clear() }
        }
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (c == '\\' && i + 1 < text.length && text[i + 1] in "\\`*_{}[]()#+-.!~>") { plain.append(text[i + 1]); i += 2; continue }

            if (c == '`') {
                val end = text.indexOf('`', i + 1)
                if (end > i + 1) { flush(); out.add(style.copy(text = text.substring(i + 1, end), code = true)); i = end + 1; continue }
            }
            if (c == '[') {
                val close = text.indexOf("](", i + 1)
                val paren = if (close > 0) text.indexOf(')', close + 2) else -1
                if (close > i + 1 && paren > close) {
                    flush()
                    val label = text.substring(i + 1, close)
                    val target = text.substring(close + 2, paren).trim()
                    val inner = ArrayList<Span>()
                    inlineInto(label, style.copy(link = target), inner)
                    out.addAll(inner)
                    i = paren + 1
                    continue
                }
            }
            if (c == 'h' && style.link == null && (text.startsWith("http://", i) || text.startsWith("https://", i))) {
                val m = url.find(text, i)
                if (m != null && m.range.first == i) {
                    flush()
                    out.add(style.copy(text = m.value, link = m.value))
                    i = m.range.last + 1
                    continue
                }
            }
            // ** / __ bold, ~~ strike
            if ((c == '*' || c == '_' || c == '~') && i + 1 < text.length && text[i + 1] == c) {
                val marker = "$c$c"
                val opensOk = i + 2 < text.length && !text[i + 2].isWhitespace() && (c != '_' || i == 0 || !isWordChar(text[i - 1]))
                if (opensOk) {
                    val end = findClose(text, marker, i + 2, requireBoundary = c == '_')
                    if (end > 0) {
                        flush()
                        inlineInto(text.substring(i + 2, end), if (c == '~') style.copy(strike = true) else style.copy(bold = true), out)
                        i = end + 2
                        continue
                    }
                }
            }
            // * / _ italic
            if (c == '*' || c == '_') {
                val opensOk = i + 1 < text.length && !text[i + 1].isWhitespace() && text[i + 1] != c &&
                    (c != '_' || i == 0 || !isWordChar(text[i - 1]))
                if (opensOk) {
                    val end = findClose(text, c.toString(), i + 1, requireBoundary = c == '_')
                    if (end > 0) {
                        flush()
                        inlineInto(text.substring(i + 1, end), style.copy(italic = true), out)
                        i = end + 1
                        continue
                    }
                }
            }
            plain.append(c)
            i++
        }
        flush()
    }

    /** Index of the closing [marker] after [from], skipping escaped ones, or -1. The char before it must not be whitespace. */
    private fun findClose(text: String, marker: String, from: Int, requireBoundary: Boolean): Int {
        var i = from
        while (i <= text.length - marker.length) {
            if (text[i] == '\\') { i += 2; continue }
            if (text.startsWith(marker, i) && i > from && !text[i - 1].isWhitespace()) {
                val after = i + marker.length
                // a single * must not be the first half of a **
                val doubled = marker.length == 1 && after < text.length && text[after] == marker[0]
                val boundaryOk = !requireBoundary || after >= text.length || !isWordChar(text[after])
                if (!doubled && boundaryOk) return i
            }
            i++
        }
        return -1
    }

    // ---- derived text ------------------------------------------------------------------------

    /** The text with every Markdown marker removed. */
    fun plain(src: String): String = buildString {
        for (b in parse(src)) {
            when (b.type) {
                BlockType.RULE -> {}
                BlockType.BLANK -> append('\n')
                BlockType.CODE -> append(b.text).append('\n')
                BlockType.BULLET -> append("• ").append(plainInline(b.text)).append('\n')
                BlockType.NUMBERED -> append(b.number).append(". ").append(plainInline(b.text)).append('\n')
                BlockType.TASK -> append(if (b.checked) "☑ " else "☐ ").append(plainInline(b.text)).append('\n')
                else -> append(plainInline(b.text)).append('\n')
            }
        }
    }.trimEnd()

    private fun plainInline(text: String) = inline(text).joinToString("") { it.text }

    fun wordCount(src: String): Int {
        if (src.isBlank()) return 0
        return plain(src).split(Regex("\\s+")).count { token -> token.any { it.isLetterOrDigit() } }
    }

    /** A single-line gist of the entry for lists: collapses line breaks. */
    fun preview(src: String, max: Int = 220): String {
        val text = plain(src).replace(Regex("\\s*\\n\\s*"), " ").trim()
        return if (text.length <= max) text else text.take(max).trimEnd() + "…"
    }

    /** The first non-empty line, as plain text, for entries without a title. */
    fun firstLine(src: String): String {
        for (b in parse(src)) {
            if (b.type == BlockType.BLANK || b.type == BlockType.RULE) continue
            val t = plainInline(b.text).trim()
            if (t.isNotEmpty()) return t
        }
        return ""
    }

    /** Flips the "[ ]" / "[x]" on source line [line]; leaves the text alone if that line isn't a task. */
    fun toggleTask(src: String, line: Int): String {
        val lines = src.replace("\r\n", "\n").split('\n').toMutableList()
        if (line !in lines.indices) return src
        val m = task.matchEntire(lines[line]) ?: return src
        val now = if (m.groupValues[2] == " ") "x" else " "
        lines[line] = "${m.groupValues[1]}- [$now] ${m.groupValues[3]}"
        return lines.joinToString("\n")
    }

    /** #tags typed in the body, lowercased, without the '#'. */
    fun hashtags(src: String): List<String> {
        val found = LinkedHashSet<String>()
        for (b in parse(src)) {
            if (b.type == BlockType.CODE || b.type == BlockType.HEADING) continue
            Regex("(?<![\\w&/#])#([\\p{L}][\\p{L}\\p{N}_-]{0,38})").findAll(b.text).forEach { found.add(it.groupValues[1].lowercase()) }
        }
        return found.toList()
    }
}

data class TextEdit(val text: String, val selStart: Int, val selEnd: Int)

/** Pure editing operations behind the formatting toolbar; they take and return text plus the selection. */
object MdEdit {
    /** Wraps the selection in [marker] (e.g. "**"); if it is already wrapped, unwraps it. With no selection, drops the cursor between a pair. */
    fun wrap(text: String, start: Int, end: Int, marker: String): TextEdit {
        val s = minOf(start, end).coerceIn(0, text.length)
        val e = maxOf(start, end).coerceIn(0, text.length)
        val m = marker.length
        if (s == e) {
            return TextEdit(text.substring(0, s) + marker + marker + text.substring(e), s + m, s + m)
        }
        val wrappedInside = e - s >= 2 * m && text.startsWith(marker, s) && text.startsWith(marker, e - m)
        if (wrappedInside) {
            val inner = text.substring(s + m, e - m)
            return TextEdit(text.substring(0, s) + inner + text.substring(e), s, s + inner.length)
        }
        val wrappedOutside = s >= m && text.startsWith(marker, s - m) && text.startsWith(marker, e)
        if (wrappedOutside) {
            return TextEdit(text.substring(0, s - m) + text.substring(s, e) + text.substring(e + m), s - m, e - m)
        }
        return TextEdit(text.substring(0, s) + marker + text.substring(s, e) + marker + text.substring(e), s + m, e + m)
    }

    private val anyPrefix = Regex("^(\\s*)(#{1,6}\\s+|[-*+]\\s+\\[[ xX]]\\s+|[-*+]\\s+|\\d{1,9}[.)]\\s+|>\\s?)")

    /**
     * Toggles [prefix] on every line the selection touches: lines that already start with it lose it; otherwise any other
     * block prefix on the line is swapped for it. A numbered list ("1. ") is numbered in order.
     */
    fun prefixLines(text: String, start: Int, end: Int, prefix: String): TextEdit {
        val s = minOf(start, end).coerceIn(0, text.length)
        val e = maxOf(start, end).coerceIn(0, text.length)
        val blockStart = text.lastIndexOf('\n', s - 1).let { if (it < 0) 0 else it + 1 }
        val blockEnd = text.indexOf('\n', e).let { if (it < 0) text.length else it }
        val lines = text.substring(blockStart, blockEnd).split('\n')
        val numbered = prefix.matches(Regex("\\d+\\.\\s"))
        val allHave = lines.filter { it.isNotBlank() }.all { l -> anyPrefix.find(l)?.let { it.groupValues[2] == prefix || (numbered && it.groupValues[2].matches(Regex("\\d+[.)]\\s+"))) } == true }
        var n = 0
        val changed = lines.map { line ->
            if (line.isBlank() && lines.size > 1) return@map line
            val m = anyPrefix.find(line)
            val indent = m?.groupValues?.get(1) ?: line.takeWhile { it == ' ' }
            val body = if (m != null) line.substring(m.value.length) else line.trimStart(' ')
            if (allHave) indent + body
            else { n++; indent + (if (numbered) "$n. " else prefix) + body }
        }
        val replaced = changed.joinToString("\n")
        val result = text.substring(0, blockStart) + replaced + text.substring(blockEnd)
        if (lines.size == 1) {
            // keep the cursor where it was, relative to the text it was in
            val cursor = (e + replaced.length - (blockEnd - blockStart)).coerceIn(blockStart, blockStart + replaced.length)
            return TextEdit(result, cursor, cursor)
        }
        return TextEdit(result, blockStart, blockStart + replaced.length)
    }

    /** Cycles the heading level of the line: none -> # -> ## -> ### -> none. */
    fun cycleHeading(text: String, cursor: Int): TextEdit {
        val c = cursor.coerceIn(0, text.length)
        val lineStart = text.lastIndexOf('\n', c - 1).let { if (it < 0) 0 else it + 1 }
        val lineEnd = text.indexOf('\n', c).let { if (it < 0) text.length else it }
        val line = text.substring(lineStart, lineEnd)
        val m = Regex("^(#{1,6})\\s+").find(line)
        val body = if (m != null) line.substring(m.value.length) else line
        val level = m?.groupValues?.get(1)?.length ?: 0
        val next = when (level) { 0 -> "# "; 1 -> "## "; 2 -> "### "; else -> "" }
        val replaced = next + body
        return TextEdit(text.substring(0, lineStart) + replaced + text.substring(lineEnd), lineStart + replaced.length, lineStart + replaced.length)
    }

    /**
     * Call after the user typed a newline at [cursor] (the char before it is '\n'): continues a list or quote on the new line,
     * or ends the list when the previous item was left empty. Returns null when nothing special applies.
     */
    fun continueList(text: String, cursor: Int): TextEdit? {
        if (cursor < 1 || cursor > text.length || text[cursor - 1] != '\n') return null
        val prevStart = text.lastIndexOf('\n', cursor - 2).let { if (it < 0) 0 else it + 1 }
        val prev = text.substring(prevStart, cursor - 1)
        val m = Regex("^(\\s*)([-*+]\\s+\\[[ xX]]\\s+|[-*+]\\s+|(\\d{1,9})([.)])\\s+|>\\s?)(.*)$").matchEntire(prev) ?: return null
        val indent = m.groupValues[1]
        val marker = m.groupValues[2]
        val rest = m.groupValues[5]
        if (rest.isBlank()) {
            // an empty item: remove it (and the newline just typed) so the cursor lands on a plain empty line
            val cleaned = text.substring(0, prevStart) + text.substring(cursor)
            return TextEdit(cleaned, prevStart, prevStart)
        }
        val next = when {
            m.groupValues[3].isNotEmpty() -> "${m.groupValues[3].toInt() + 1}${m.groupValues[4]} "
            marker.contains('[') -> marker.replace(Regex("\\[[xX]]"), "[ ]")
            else -> marker
        }
        val insert = indent + next
        return TextEdit(text.substring(0, cursor) + insert + text.substring(cursor), cursor + insert.length, cursor + insert.length)
    }

    fun insertAtCursor(text: String, start: Int, end: Int, insert: String): TextEdit {
        val s = minOf(start, end).coerceIn(0, text.length)
        val e = maxOf(start, end).coerceIn(0, text.length)
        return TextEdit(text.substring(0, s) + insert + text.substring(e), s + insert.length, s + insert.length)
    }

    /** Turns the selection into a link with an empty target and selects the target for typing. */
    fun link(text: String, start: Int, end: Int, url: String = ""): TextEdit {
        val s = minOf(start, end).coerceIn(0, text.length)
        val e = maxOf(start, end).coerceIn(0, text.length)
        val label = text.substring(s, e).ifEmpty { "link" }
        val md = "[$label]($url)"
        val urlStart = s + label.length + 3
        return TextEdit(text.substring(0, s) + md + text.substring(e), urlStart, urlStart + url.length)
    }
}

/** Keeps a bounded history of text snapshots for undo / redo. */
class UndoStack(private val limit: Int = 200) {
    private val undo = ArrayDeque<String>()
    private val redo = ArrayDeque<String>()
    private var current: String = ""

    fun reset(text: String) { undo.clear(); redo.clear(); current = text }

    /** Records a new state; identical text is ignored. A new edit clears the redo history. */
    fun push(text: String) {
        if (text == current) return
        undo.addLast(current)
        if (undo.size > limit) undo.removeFirst()
        redo.clear()
        current = text
    }

    val canUndo get() = undo.isNotEmpty()
    val canRedo get() = redo.isNotEmpty()

    fun undo(): String? {
        val prev = undo.removeLastOrNull() ?: return null
        redo.addLast(current)
        current = prev
        return prev
    }

    fun redo(): String? {
        val next = redo.removeLastOrNull() ?: return null
        undo.addLast(current)
        current = next
        return next
    }
}
