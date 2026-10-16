package com.naryzach.journal.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckBox
import androidx.compose.material.icons.outlined.CheckBoxOutlineBlank
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.naryzach.journal.core.BlockType
import com.naryzach.journal.core.Md
import com.naryzach.journal.ui.theme.writing

/** Inline Markdown as styled text; links are real links (tap to open). */
fun inlineAnnotated(text: String, linkColor: Color, codeBackground: Color): AnnotatedString = buildAnnotatedString {
    for (s in Md.inline(text)) {
        val style = SpanStyle(
            fontWeight = if (s.bold) FontWeight.Bold else null,
            fontStyle = if (s.italic) FontStyle.Italic else null,
            textDecoration = if (s.strike) TextDecoration.LineThrough else null,
            fontFamily = if (s.code) FontFamily.Monospace else null,
            background = if (s.code) codeBackground else Color.Unspecified,
        )
        if (s.link != null) {
            withLink(LinkAnnotation.Url(s.link, TextLinkStyles(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline)))) {
                withStyle(style) { append(s.text) }
            }
        } else withStyle(style) { append(s.text) }
    }
}

/** Renders an entry's Markdown. A task's box can be ticked when [onToggleTask] is given (the argument is the source line). */
@Composable
fun MarkdownView(md: String, modifier: Modifier = Modifier, onToggleTask: ((Int) -> Unit)? = null) {
    val w = MaterialTheme.writing
    val ink = MaterialTheme.colorScheme.onSurface
    val soft = MaterialTheme.colorScheme.onSurfaceVariant
    val link = MaterialTheme.colorScheme.primary
    val codeBg = MaterialTheme.colorScheme.surfaceContainerHigh
    val body = TextStyle(fontFamily = w.family, fontSize = (17 * w.scale).sp, lineHeight = (27 * w.scale).sp, color = ink)
    val blocks = remember(md) { Md.parse(md) }

    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        for (b in blocks) {
            when (b.type) {
                BlockType.BLANK -> Spacer(Modifier.height((10 * w.scale).dp))
                BlockType.HEADING -> {
                    val size = when (b.level) { 1 -> 26; 2 -> 22; 3 -> 19; else -> 17 }
                    Text(
                        inlineAnnotated(b.text, link, codeBg),
                        style = body.copy(fontSize = (size * w.scale).sp, lineHeight = ((size + 8) * w.scale).sp, fontWeight = FontWeight.Bold),
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
                BlockType.PARAGRAPH -> Text(inlineAnnotated(b.text, link, codeBg), style = body)
                BlockType.BULLET -> Row(Modifier.padding(start = (b.level * 20).dp)) {
                    Text("•", style = body, modifier = Modifier.width(22.dp))
                    Text(inlineAnnotated(b.text, link, codeBg), style = body, modifier = Modifier.weight(1f))
                }
                BlockType.NUMBERED -> Row(Modifier.padding(start = (b.level * 20).dp)) {
                    Text("${b.number}.", style = body.copy(color = soft), modifier = Modifier.width(28.dp))
                    Text(inlineAnnotated(b.text, link, codeBg), style = body, modifier = Modifier.weight(1f))
                }
                BlockType.TASK -> Row(Modifier.padding(start = (b.level * 20).dp), verticalAlignment = Alignment.Top) {
                    Icon(
                        if (b.checked) Icons.Filled.CheckBox else Icons.Outlined.CheckBoxOutlineBlank, if (b.checked) "Done" else "Not done",
                        Modifier.padding(top = 3.dp, end = 8.dp).size((22 * w.scale).dp)
                            .then(if (onToggleTask != null) Modifier.clip(RoundedCornerShape(4.dp)).clickable { onToggleTask(b.line) } else Modifier),
                        tint = if (b.checked) MaterialTheme.colorScheme.primary else soft,
                    )
                    Text(
                        inlineAnnotated(b.text, link, codeBg),
                        style = if (b.checked) body.copy(color = soft, textDecoration = TextDecoration.LineThrough) else body,
                        modifier = Modifier.weight(1f),
                    )
                }
                BlockType.QUOTE -> Row(Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min)) {
                    Box(Modifier.width(3.dp).fillMaxHeight().clip(RoundedCornerShape(2.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.5f)))
                    Text(
                        inlineAnnotated(b.text, link, codeBg),
                        style = body.copy(fontStyle = FontStyle.Italic, color = soft),
                        modifier = Modifier.padding(start = 12.dp),
                    )
                }
                BlockType.CODE -> Text(
                    b.text,
                    style = body.copy(fontFamily = FontFamily.Monospace, fontSize = (14 * w.scale).sp, lineHeight = (20 * w.scale).sp),
                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp).clip(RoundedCornerShape(10.dp)).background(codeBg).padding(12.dp),
                )
                BlockType.RULE -> HorizontalDivider(Modifier.padding(vertical = 10.dp), color = MaterialTheme.colorScheme.outlineVariant)
            }
        }
    }
}
