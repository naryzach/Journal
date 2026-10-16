package com.naryzach.journal.data.io

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.text.style.LeadingMarginSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import android.text.style.TypefaceSpan
import com.naryzach.journal.core.BlockType
import com.naryzach.journal.core.ExportEntry
import com.naryzach.journal.core.MOOD_NAMES
import com.naryzach.journal.core.Md
import com.naryzach.journal.data.media.MediaFiles
import java.io.OutputStream
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.min

/** Lays entries out as a readable book: a header per entry, the text with its formatting, photos, then tags and mood. */
class PdfExporter(private val media: MediaFiles) {
    private val letter = Locale.getDefault().country in setOf("US", "CA", "MX")
    private val pageW = if (letter) 612 else 595
    private val pageH = if (letter) 792 else 842
    private val margin = 54f
    private val contentW get() = pageW - 2 * margin
    private val bottom get() = pageH - margin - 10f

    private val ink = Color.rgb(34, 38, 36)
    private val soft = Color.rgb(110, 116, 112)
    private val accent = Color.rgb(47, 93, 80)

    private val body = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = ink; textSize = 11f; typeface = Typeface.SERIF }
    private val dateP = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = accent; textSize = 9.5f; typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD); letterSpacing = 0.06f }
    private val titleP = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = ink; textSize = 19f; typeface = Typeface.create(Typeface.SERIF, Typeface.BOLD) }
    private val metaP = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = soft; textSize = 9f; typeface = Typeface.SANS_SERIF }
    private val footP = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = soft; textSize = 8.5f; typeface = Typeface.SANS_SERIF; textAlign = Paint.Align.CENTER }
    private val rulePaint = Paint().apply { color = Color.rgb(220, 216, 208); strokeWidth = 0.7f }

    private lateinit var doc: PdfDocument
    private var page: PdfDocument.Page? = null
    private var canvas: Canvas? = null
    private var y = margin
    private var pageNo = 0
    private var runningTitle = ""

    fun write(out: OutputStream, entries: List<ExportEntry>, title: String) {
        doc = PdfDocument()
        runningTitle = title
        page = null
        pageNo = 0
        try {
            newPage()
            // title block
            drawText(title, TextPaint(titleP).apply { textSize = 26f })
            val range = entries.takeIf { it.isNotEmpty() }?.let {
                val f = DateTimeFormatter.ofPattern("MMM d, yyyy")
                "${it.first().dateTime.format(f)} – ${it.last().dateTime.format(f)}  ·  ${it.size} ${if (it.size == 1) "entry" else "entries"}"
            }.orEmpty()
            if (range.isNotEmpty()) drawText(range, metaP, gapAfter = 18f)
            for ((i, e) in entries.withIndex()) {
                if (i > 0) { y += 10f; rule(); y += 14f }
                entry(e)
            }
            finishPage()
            doc.writeTo(out)
        } finally {
            doc.close()
        }
    }

    // ---- page handling ---------------------------------------------------------------------------

    private fun newPage() {
        finishPage()
        pageNo++
        val p = doc.startPage(PdfDocument.PageInfo.Builder(pageW, pageH, pageNo).create())
        page = p
        canvas = p.canvas
        y = margin
    }

    private fun finishPage() {
        val p = page ?: return
        canvas?.drawText("$runningTitle  ·  $pageNo", pageW / 2f, pageH - 28f, footP)
        doc.finishPage(p)
        page = null
        canvas = null
    }

    private fun ensure(height: Float) {
        if (y + height > bottom) newPage()
    }

    private fun rule() {
        ensure(4f)
        canvas!!.drawLine(margin, y, pageW - margin, y, rulePaint)
    }

    private fun layoutOf(text: CharSequence, paint: TextPaint, width: Int = contentW.toInt(), spacingMult: Float = 1.18f): StaticLayout =
        StaticLayout.Builder.obtain(text, 0, text.length, paint, width).setLineSpacing(0f, spacingMult).setAlignment(Layout.Alignment.ALIGN_NORMAL).build()

    private fun drawText(text: CharSequence, paint: TextPaint, gapAfter: Float = 6f) {
        if (text.isEmpty()) return
        drawLayout(layoutOf(text, paint))
        y += gapAfter
    }

    /** Draws a layout, moving to a new page between lines when it doesn't fit. */
    private fun drawLayout(layout: StaticLayout) {
        var line = 0
        while (line < layout.lineCount) {
            if (y + (layout.getLineBottom(line) - layout.getLineTop(line)) > bottom) newPage()
            // how many lines fit in the room that is left
            var last = line
            val startTop = layout.getLineTop(line)
            while (last + 1 < layout.lineCount && y + (layout.getLineBottom(last + 1) - startTop) <= bottom) last++
            val height = (layout.getLineBottom(last) - startTop).toFloat()
            val c = canvas!!
            c.save()
            c.clipRect(margin, y, margin + contentW, y + height)
            c.translate(margin, y - startTop)
            layout.draw(c)
            c.restore()
            y += height
            line = last + 1
            if (line < layout.lineCount) newPage()
        }
    }

    // ---- entries ---------------------------------------------------------------------------------

    private fun entry(e: ExportEntry) {
        ensure(110f)
        val f = DateTimeFormatter.ofPattern("EEEE, MMMM d, yyyy  ·  h:mm a")
        drawText(e.dateTime.format(f).uppercase(), dateP, gapAfter = 4f)
        if (e.title.isNotBlank()) drawText(e.title, titleP, gapAfter = 4f)
        val meta = listOfNotNull(e.journal.takeIf { it.isNotBlank() }, e.place.takeIf { it.isNotBlank() }, e.weather.takeIf { it.isNotBlank() }).joinToString("  ·  ")
        if (meta.isNotEmpty()) drawText(meta, metaP, gapAfter = 8f) else y += 4f
        val styled = styled(e.body)
        if (styled.isNotEmpty()) drawText(styled, body, gapAfter = 8f)
        for (m in e.photos) photo(m.storedName)
        val extras = ArrayList<String>()
        if (e.tags.isNotEmpty()) extras.add(e.tags.joinToString("  ") { "#$it" })
        if (e.mood in 1..5) extras.add("Mood: ${MOOD_NAMES[e.mood]}")
        if (e.audio.isNotEmpty()) extras.add("${e.audio.size} voice note${if (e.audio.size == 1) "" else "s"} (not included in the PDF)")
        if (extras.isNotEmpty()) drawText(extras.joinToString("   ·   "), metaP)
    }

    private fun photo(storedName: String) {
        val file = media.fileOrNull(storedName)?.takeIf { it.exists() } ?: return
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        if (bounds.outWidth <= 0) return
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 1200) sample *= 2
        val bmp: Bitmap = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return
        val maxH = 300f
        val scale = min(contentW / bmp.width, maxH / bmp.height).coerceAtMost(1f * contentW / bmp.width)
        val w = bmp.width * scale
        val h = bmp.height * scale
        ensure(h + 10f)
        val c = canvas!!
        c.drawBitmap(bmp, null, android.graphics.RectF(margin, y, margin + w, y + h), Paint(Paint.FILTER_BITMAP_FLAG))
        y += h + 10f
        bmp.recycle()
    }

    /** Markdown as an Android spannable: headings, bold, italic, strike, code, lists and quotes. */
    private fun styled(md: String): CharSequence {
        val sb = SpannableStringBuilder()
        for (b in Md.parse(md)) {
            val start = sb.length
            when (b.type) {
                BlockType.BLANK -> { sb.append('\n'); continue }
                BlockType.RULE -> { sb.append("—————"); sb.setSpan(ForegroundColorSpan(soft), start, sb.length, 0) }
                BlockType.CODE -> {
                    sb.append(b.text)
                    sb.setSpan(TypefaceSpan("monospace"), start, sb.length, 0)
                    sb.setSpan(BackgroundColorSpan(Color.rgb(240, 238, 232)), start, sb.length, 0)
                    sb.setSpan(RelativeSizeSpan(0.9f), start, sb.length, 0)
                }
                else -> {
                    val prefix = when (b.type) {
                        BlockType.BULLET -> "•  "
                        BlockType.NUMBERED -> "${b.number}.  "
                        BlockType.TASK -> if (b.checked) "☑  " else "☐  "
                        BlockType.QUOTE -> "“"
                        else -> ""
                    }
                    sb.append("    ".repeat(b.level)).append(prefix)
                    inline(sb, b.text)
                    when (b.type) {
                        BlockType.HEADING -> {
                            sb.setSpan(StyleSpan(Typeface.BOLD), start, sb.length, 0)
                            sb.setSpan(RelativeSizeSpan(when (b.level) { 1 -> 1.45f; 2 -> 1.25f; 3 -> 1.1f; else -> 1f }), start, sb.length, 0)
                        }
                        BlockType.QUOTE -> {
                            sb.append('”')
                            sb.setSpan(StyleSpan(Typeface.ITALIC), start, sb.length, 0)
                            sb.setSpan(ForegroundColorSpan(soft), start, sb.length, 0)
                            sb.setSpan(LeadingMarginSpan.Standard(14), start, sb.length, 0)
                        }
                        BlockType.TASK -> if (b.checked) sb.setSpan(ForegroundColorSpan(soft), start, sb.length, 0)
                        else -> {}
                    }
                }
            }
            sb.append('\n')
        }
        while (sb.isNotEmpty() && sb[sb.length - 1] == '\n') sb.delete(sb.length - 1, sb.length)
        return sb
    }

    private fun inline(sb: SpannableStringBuilder, text: String) {
        for (s in Md.inline(text)) {
            val a = sb.length
            sb.append(s.text)
            val b = sb.length
            if (s.bold && s.italic) sb.setSpan(StyleSpan(Typeface.BOLD_ITALIC), a, b, 0)
            else if (s.bold) sb.setSpan(StyleSpan(Typeface.BOLD), a, b, 0)
            else if (s.italic) sb.setSpan(StyleSpan(Typeface.ITALIC), a, b, 0)
            if (s.strike) sb.setSpan(StrikethroughSpan(), a, b, 0)
            if (s.code) { sb.setSpan(TypefaceSpan("monospace"), a, b, 0); sb.setSpan(BackgroundColorSpan(Color.rgb(240, 238, 232)), a, b, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
            if (s.link != null) sb.setSpan(ForegroundColorSpan(accent), a, b, 0)
        }
    }
}
