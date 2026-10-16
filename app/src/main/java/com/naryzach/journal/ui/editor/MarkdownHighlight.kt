package com.naryzach.journal.ui.editor

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextDecoration

/**
 * Styles Markdown while it is being typed: the text stays exactly as typed (so the cursor never jumps), but markers are dimmed
 * and what they wrap is shown bold, italic and so on.
 */
class MarkdownHighlight(private val dim: Color, private val accent: Color, private val codeBg: Color) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText = TransformedText(highlight(text.text), OffsetMapping.Identity)

    private val heading = Regex("^(#{1,6})\\s")
    private val listMarker = Regex("^(\\s*)([-*+]\\s+\\[[ xX]]|[-*+]|\\d{1,9}[.)])\\s")
    private val quote = Regex("^>\\s?")
    private val bold = Regex("\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*")
    private val italicStar = Regex("(?<![*\\w])\\*(?=[^\\s*])(.+?)(?<=[^\\s*])\\*(?![*\\w])")
    private val italicUnderscore = Regex("(?<!\\w)_(?=[^\\s_])(.+?)(?<=[^\\s_])_(?!\\w)")
    private val strike = Regex("~~(?=\\S)(.+?)(?<=\\S)~~")
    private val code = Regex("`[^`\\n]+`")
    private val link = Regex("\\[[^\\]\\n]+]\\([^)\\n]*\\)")
    private val url = Regex("https?://[^\\s<>()\\[\\]]+")
    private val hashtag = Regex("(?<![\\w&/#])#\\p{L}[\\p{L}\\p{N}_-]{0,38}")

    fun highlight(text: String): AnnotatedString = buildAnnotatedString {
        append(text)
        if (text.isEmpty()) return@buildAnnotatedString
        var pos = 0
        var inFence = false
        for (line in text.split('\n')) {
            val start = pos
            pos += line.length + 1
            if (line.trimStart().startsWith("```")) {
                inFence = !inFence
                addStyle(SpanStyle(color = dim, fontFamily = FontFamily.Monospace), start, start + line.length)
                continue
            }
            if (inFence) { addStyle(SpanStyle(fontFamily = FontFamily.Monospace, background = codeBg), start, start + line.length); continue }
            heading.find(line)?.let { m ->
                addStyle(SpanStyle(fontWeight = FontWeight.Bold), start, start + line.length)
                addStyle(SpanStyle(color = dim), start, start + m.value.length)
            }
            listMarker.find(line)?.let { m ->
                val from = start + m.groupValues[1].length
                addStyle(SpanStyle(color = accent, fontWeight = FontWeight.Bold), from, start + m.value.length)
            }
            quote.find(line)?.let { m ->
                addStyle(SpanStyle(color = dim), start, start + m.value.length)
                addStyle(SpanStyle(fontStyle = FontStyle.Italic), start + m.value.length, start + line.length)
            }
        }
        fun mark(re: Regex, open: Int, style: SpanStyle) {
            for (m in re.findAll(text)) {
                val a = m.range.first
                val b = m.range.last + 1
                if (b - a <= 2 * open) continue
                addStyle(SpanStyle(color = dim), a, a + open)
                addStyle(SpanStyle(color = dim), b - open, b)
                addStyle(style, a + open, b - open)
            }
        }
        mark(bold, 2, SpanStyle(fontWeight = FontWeight.Bold))
        mark(italicStar, 1, SpanStyle(fontStyle = FontStyle.Italic))
        mark(italicUnderscore, 1, SpanStyle(fontStyle = FontStyle.Italic))
        mark(strike, 2, SpanStyle(textDecoration = TextDecoration.LineThrough))
        mark(code, 1, SpanStyle(fontFamily = FontFamily.Monospace, background = codeBg))
        for (m in link.findAll(text)) addStyle(SpanStyle(color = accent), m.range.first, m.range.last + 1)
        for (m in url.findAll(text)) addStyle(SpanStyle(color = accent, textDecoration = TextDecoration.Underline), m.range.first, m.range.last + 1)
        for (m in hashtag.findAll(text)) addStyle(SpanStyle(color = accent), m.range.first, m.range.last + 1)
    }
}
