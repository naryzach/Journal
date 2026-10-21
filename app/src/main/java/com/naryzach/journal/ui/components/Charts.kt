package com.naryzach.journal.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.naryzach.journal.core.Insights
import com.naryzach.journal.core.MoodPoint
import com.naryzach.journal.ui.theme.extra
import java.time.DayOfWeek
import java.time.LocalDate

/** A GitHub-style grid: one column per week, one row per weekday, shaded by how much was written that day.
 * Horizontally scrollable so users can explore their entire writing history back in time.
 */
@Composable
fun HeatmapChart(
    wordsPerDay: Map<Long, Int>,
    today: LocalDate,
    weeks: Int,
    weekStart: DayOfWeek,
    modifier: Modifier = Modifier,
) {
    val heat = MaterialTheme.extra.heat
    val typical = Insights.typicalWords(wordsPerDay)
    val start = Insights.heatmapStart(today, weeks, weekStart)
    val cellDp = 13.dp
    val gapDp = 3.dp
    val heightDp = ((7 * 13) + (6 * 3)).dp
    val widthDp = (weeks * 13 + (weeks - 1).coerceAtLeast(0) * 3).dp

    val scrollState = rememberScrollState()
    LaunchedEffect(weeks) {
        scrollState.scrollTo(scrollState.maxValue)
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .horizontalScroll(scrollState),
    ) {
        Canvas(
            Modifier
                .width(widthDp)
                .height(heightDp)
        ) {
            val cell = cellDp.toPx()
            val gap = gapDp.toPx()
            val radius = CornerRadius(cell * 0.25f)
            for (w in 0 until weeks) for (d in 0 until 7) {
                val day = start.plusDays((w * 7 + d).toLong())
                if (day.isAfter(today)) continue
                val level = Insights.heatLevel(wordsPerDay[day.toEpochDay()] ?: 0, typical)
                drawRoundRect(
                    heat[level],
                    Offset(w * (cell + gap), d * (cell + gap)),
                    Size(cell, cell),
                    radius,
                )
            }
        }
    }
}

@Composable
fun HeatLegend(modifier: Modifier = Modifier) {
    val heat = MaterialTheme.extra.heat
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("Less", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        heat.forEach { Box(Modifier.size(11.dp).clip(RoundedCornerShape(3.dp)).background(it)) }
        Text("More", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Mood over time, 1 (awful) at the bottom to 5 (great) at the top, with faint guide lines. */
@Composable
fun MoodLineChart(points: List<MoodPoint>, fromDay: Long, toDay: Long, modifier: Modifier = Modifier) {
    val grid = MaterialTheme.colorScheme.outlineVariant
    val line = MaterialTheme.colorScheme.primary
    val dots = MaterialTheme.extra.mood
    Canvas(modifier.fillMaxWidth().height(120.dp)) {
        val padV = 8.dp.toPx()
        val h = size.height - 2 * padV
        fun y(v: Double) = padV + (h * (1 - (v - 1) / 4.0)).toFloat()
        for (lvl in 1..5) drawLine(grid.copy(alpha = if (lvl == 3) 0.9f else 0.45f), Offset(0f, y(lvl.toDouble())), Offset(size.width, y(lvl.toDouble())), strokeWidth = 1.dp.toPx())
        if (points.isEmpty()) return@Canvas
        val span = (toDay - fromDay).coerceAtLeast(1).toFloat()
        fun x(day: Long) = ((day - fromDay) / span).coerceIn(0f, 1f) * (size.width - 8.dp.toPx()) + 4.dp.toPx()
        val path = Path()
        points.forEachIndexed { i, p -> val px = x(p.epochDay); val py = y(p.average); if (i == 0) path.moveTo(px, py) else path.lineTo(px, py) }
        if (points.size > 1) drawPath(path, line, style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round))
        points.forEach { p ->
            val lvl = p.average.toInt().coerceIn(1, 5)
            drawCircle(dots[lvl], 3.5.dp.toPx(), Offset(x(p.epochDay), y(p.average)))
        }
    }
}

/** A labelled horizontal bar: for top tags, journals and so on. */
@Composable
fun HBar(label: String, value: Int, max: Int, valueText: String, color: Color, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.width(96.dp), style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Box(Modifier.weight(1f).height(14.dp).clip(RoundedCornerShape(7.dp)).background(MaterialTheme.colorScheme.surfaceContainerHigh)) {
            Box(Modifier.fillMaxHeight().fillMaxWidth(if (max > 0) (value.toFloat() / max).coerceIn(0.02f, 1f) else 0f).clip(RoundedCornerShape(7.dp)).background(color))
        }
        Text(valueText, Modifier.width(48.dp).padding(start = 8.dp), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Vertical bars with a label under each; the tallest is drawn in the strong colour. */
@Composable
fun ColumnBars(labels: List<String>, values: List<Int>, modifier: Modifier = Modifier, barHeight: Dp = 84.dp) {
    val max = values.maxOrNull()?.coerceAtLeast(1) ?: 1
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        labels.forEachIndexed { i, label ->
            val v = values.getOrElse(i) { 0 }
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("$v", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Box(Modifier.height(barHeight).fillMaxWidth(), contentAlignment = Alignment.BottomCenter) {
                    Box(
                        Modifier.fillMaxWidth(0.7f).height(if (v == 0) 3.dp else barHeight * (v.toFloat() / max)).clip(RoundedCornerShape(topStart = 6.dp, topEnd = 6.dp))
                            .background(if (v == max && v > 0) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.primary.copy(alpha = 0.35f))
                    )
                }
                Text(label, style = MaterialTheme.typography.labelSmall, fontWeight = if (v == max && v > 0) FontWeight.Bold else FontWeight.Normal)
                Spacer(Modifier.height(2.dp))
            }
        }
    }
}
