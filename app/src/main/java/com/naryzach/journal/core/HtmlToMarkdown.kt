package com.naryzach.journal.core

/**
 * Turns the small subset of HTML that diary apps keep their text in (paragraphs, line breaks, bold / italic, headings,
 * lists, links, quotes) into this app's Markdown. Anything it doesn't know is dropped but its text is kept.
 *
 * Every `<p>` is one line and an empty `<p>` is a blank line, which is how those editors show them, and characters that
 * would turn into formatting here (`*`, `_`, a leading `#` or `-` ...) are escaped so the text reads exactly as it was.
 */
object HtmlToMarkdown {
    private val comment = Regex("<!--.*?-->|<[!?][^>]*>", RegexOption.DOT_MATCHES_ALL)
    private val tagRe = Regex("<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:\"[^\"]*\"|'[^']*'|[^>\"'])*)>")
    private val hrefRe = Regex("href\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", RegexOption.IGNORE_CASE)
    private val urlRe = Regex("https?://[^\\s<>]+")
    private val spaces = Regex("\\s+")
    private val entityRe = Regex("&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);")
    private val headingStart = Regex("^#{1,6}(\\s|$)")
    private val numberStart = Regex("^\\d{1,9}([.)])(\\s|$)")

    private val named = mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to " ", "hellip" to "…", "mdash" to "—",
        "ndash" to "–", "lsquo" to "‘", "rsquo" to "’", "ldquo" to "“", "rdquo" to "”", "bull" to "•", "copy" to "©",
    )

    fun convert(html: String): String {
        if (html.isBlank()) return ""
        if ('<' !in html) return plainLines(decodeEntities(html))
        val src = comment.replace(html, "")
        val c = Converter()
        var pos = 0
        for (m in tagRe.findAll(src)) {
            if (m.range.first > pos) c.text(src.substring(pos, m.range.first))
            c.tag(m.groupValues[2].lowercase(), m.groupValues[1] == "/", m.groupValues[3])
            pos = m.range.last + 1
        }
        if (pos < src.length) c.text(src.substring(pos))
        return c.finish()
    }

    fun decodeEntities(s: String): String {
        val decoded = if ('&' !in s) s else entityRe.replace(s) { m ->
            val g = m.groupValues[1]
            val cp = when {
                g[0] == '#' && (g[1] == 'x' || g[1] == 'X') -> g.substring(2).toIntOrNull(16)
                g[0] == '#' -> g.substring(1).toIntOrNull()
                else -> return@replace named[g] ?: m.value
            }
            if (cp == null || cp !in 1..0x10FFFF || cp in 0xD800..0xDFFF) m.value else String(Character.toChars(cp))
        }
        return decoded.replace('\u00a0', ' ')
    }

    private fun plainLines(text: String): String =
        tidy(text.replace("\r\n", "\n").replace('\r', '\n').split('\n').map { escapeLineStart(escape(it.trim(), false)) })

    // ---- escaping ----------------------------------------------------------------------------------

    /** Escapes what would read as formatting here, leaving bare web addresses alone so they stay clickable. */
    internal fun escape(s: String, inLink: Boolean): String {
        val urls = urlRe.findAll(s).map { it.range }.toList()
        val sb = StringBuilder(s.length + 4)
        var u = 0
        var i = 0
        while (i < s.length) {
            while (u < urls.size && urls[u].last < i) u++
            if (u < urls.size && i >= urls[u].first) { sb.append(s, i, urls[u].last + 1); i = urls[u].last + 1; continue }
            val c = s[i]
            when {
                c == '\\' || c == '*' || c == '`' || c == '[' -> sb.append('\\').append(c)
                c == ']' && inLink -> sb.append("\\]")
                c == '_' && (i == 0 || !s[i - 1].isLetterOrDigit()) -> sb.append("\\_")
                c == '~' && ((i + 1 < s.length && s[i + 1] == '~') || (i > 0 && s[i - 1] == '~')) -> sb.append("\\~")
                else -> sb.append(c)
            }
            i++
        }
        return sb.toString()
    }

    /** A line that starts like a heading, quote, list or rule would become one; a backslash keeps it plain text. */
    private fun escapeLineStart(s: String): String = when {
        s.isEmpty() -> s
        s[0] == '#' && headingStart.containsMatchIn(s) -> "\\$s"
        s[0] == '>' -> "\\$s"
        (s[0] == '-' || s[0] == '+') && (s.length == 1 || s[1].isWhitespace() || s[1] == s[0]) -> "\\$s"
        else -> numberStart.find(s)?.let { m -> val at = m.groups[1]!!.range.first; s.substring(0, at) + "\\" + s.substring(at) } ?: s
    }

    private fun tidy(lines: List<String>): String {
        val out = ArrayList<String>()
        var blanks = 0
        for (l in lines) {
            val t = l.trimEnd()
            if (t.isEmpty()) { blanks++; if (blanks <= 2 && out.isNotEmpty()) out.add("") } else { blanks = 0; out.add(t) }
        }
        while (out.isNotEmpty() && out.last().isEmpty()) out.removeAt(out.lastIndex)
        return out.joinToString("\n")
    }

    // ---- converter -----------------------------------------------------------------------------------

    private data class Run(val text: String, val bold: Boolean, val italic: Boolean, val strike: Boolean, val code: Boolean, val href: String?) {
        fun sameStyle(o: Run) = bold == o.bold && italic == o.italic && strike == o.strike && code == o.code && href == o.href
    }

    private fun render(runs: List<Run>): String {
        val merged = ArrayList<Run>()
        for (r in runs) {
            val last = merged.lastOrNull()
            if (last != null && last.sameStyle(r)) merged[merged.lastIndex] = last.copy(text = last.text + r.text) else merged.add(r)
        }
        val sb = StringBuilder()
        for (r in merged) {
            val core = r.text.trim()
            if (core.isEmpty()) { sb.append(r.text); continue }
            val lead = r.text.takeWhile { it.isWhitespace() }
            val trail = r.text.takeLastWhile { it.isWhitespace() }
            var s = if (r.code) "`" + core.replace('`', '\'') + "`" else escape(core, r.href != null)
            // the markers must touch the words, so whitespace is moved outside them
            if (r.bold && r.italic) s = "**_${s}_**" else if (r.bold) s = "**$s**" else if (r.italic) s = "*$s*"
            if (r.strike) s = "~~$s~~"
            if (r.href != null) s = "[$s](${r.href.replace(" ", "%20").replace("(", "%28").replace(")", "%29")})"
            sb.append(lead).append(s).append(trail)
        }
        return sb.toString()
    }

    private class Converter {
        val out = ArrayList<String>()
        var line = ArrayList<Run>()
        var prefixFirst: String? = null
        var quote = 0
        var skip = 0
        var bold = 0; var italic = 0; var strike = 0; var code = 0
        val hrefs = ArrayList<String>()
        /** One entry per open list: true when numbered, plus the item counter. */
        val lists = ArrayList<BooleanArray>()
        val counters = ArrayList<Int>()
        var lastWasBreak = false

        private fun hasText() = line.any { it.text.isNotBlank() }

        private fun emit(allowBlank: Boolean) {
            val body = render(line).trim()
            line = ArrayList()
            if (body.isEmpty()) { if (allowBlank) out.add(""); return }
            val first = prefixFirst
            val indent = if (first == null && lists.isNotEmpty()) "  ".repeat(lists.size) else ""
            val text = if (first == null && quote == 0 && lists.isEmpty()) escapeLineStart(body) else body
            out.add("> ".repeat(quote) + (first ?: indent) + text)
            prefixFirst = null
        }

        private fun flushText() { if (hasText()) emit(false); lastWasBreak = false }

        private fun endParagraph() {
            if (hasText()) emit(false) else if (!lastWasBreak && lists.isEmpty()) { line = ArrayList(); out.add("") }
            lastWasBreak = false
        }

        fun text(raw: String) {
            if (skip > 0) return
            var t = spaces.replace(decodeEntities(raw), " ")
            if (!hasText()) t = t.trimStart()
            if (t.isEmpty()) return
            line.add(Run(t, bold > 0, italic > 0, strike > 0, code > 0, hrefs.lastOrNull()?.takeIf { it.isNotEmpty() }))
            if (t.isNotBlank()) lastWasBreak = false
        }

        fun tag(name: String, closing: Boolean, attrs: String) {
            if (skip > 0) { if (closing && (name == "script" || name == "style")) skip--; return }
            when (name) {
                "script", "style" -> if (!closing) skip++
                "p" -> if (closing) endParagraph() else flushText()
                "div", "section", "article", "table", "tr", "figure", "pre", "header", "footer" -> flushText()
                "br" -> { if (!closing) { emit(true); lastWasBreak = true } }
                "hr" -> { flushText(); out.add("---") }
                "h1", "h2", "h3", "h4", "h5", "h6" -> { flushText(); prefixFirst = if (closing) null else "#".repeat(name[1] - '0') + " " }
                "blockquote" -> { flushText(); if (closing) quote = maxOf(0, quote - 1) else quote++ }
                "ul", "ol" -> {
                    flushText()
                    if (closing) { if (lists.isNotEmpty()) { lists.removeAt(lists.lastIndex); counters.removeAt(counters.lastIndex) } }
                    else { lists.add(booleanArrayOf(name == "ol")); counters.add(0) }
                }
                "li" -> {
                    flushText()
                    if (!closing) {
                        if (lists.isEmpty()) { lists.add(booleanArrayOf(false)); counters.add(0) }
                        counters[counters.lastIndex] = counters.last() + 1
                        prefixFirst = "  ".repeat(lists.size - 1) + if (lists.last()[0]) "${counters.last()}. " else "- "
                    }
                }
                "b", "strong" -> bold = maxOf(0, bold + if (closing) -1 else 1)
                "i", "em" -> italic = maxOf(0, italic + if (closing) -1 else 1)
                "s", "strike", "del" -> strike = maxOf(0, strike + if (closing) -1 else 1)
                "code", "tt" -> code = maxOf(0, code + if (closing) -1 else 1)
                "a" -> if (closing) { if (hrefs.isNotEmpty()) hrefs.removeAt(hrefs.lastIndex) } else {
                    val m = hrefRe.find(attrs)
                    hrefs.add(decodeEntities(m?.let { it.groupValues[1].ifEmpty { it.groupValues[2].ifEmpty { it.groupValues[3] } } }.orEmpty()))
                }
            }
        }

        fun finish(): String { flushText(); return tidy(out) }
    }
}
