package com.naryzach.journal.ui.insights

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Insights
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.core.EntryStat
import com.naryzach.journal.core.Insights
import com.naryzach.journal.core.MOOD_NAMES
import com.naryzach.journal.core.TimeOfDay
import com.naryzach.journal.ui.calendar.weekStartOf
import com.naryzach.journal.ui.components.AppCard
import com.naryzach.journal.ui.components.ColumnBars
import com.naryzach.journal.ui.components.EmptyState
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.HBar
import com.naryzach.journal.ui.components.HeatLegend
import com.naryzach.journal.ui.components.HeatmapChart
import com.naryzach.journal.ui.components.MoodIcon
import com.naryzach.journal.ui.components.MoodLineChart
import com.naryzach.journal.ui.components.SectionTitle
import com.naryzach.journal.ui.components.StatGrid
import com.naryzach.journal.ui.components.StatTile
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.components.moodColor
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

private enum class Range(val label: String, val days: Long?) {
    MONTH("30 days", 30), QUARTER("90 days", 90), YEAR("1 year", 365), ALL("All time", null)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InsightsScreen(onOpenTag: (String) -> Unit) {
    val c = container()
    val stats by c.stats.collectAsStateWithLifecycle()
    val settings by c.settings.settings.collectAsStateWithLifecycle(initialValue = com.naryzach.journal.data.settings.AppSettings())
    val tagCounts by c.repo.tagCounts.collectAsStateWithLifecycle(initialValue = emptyList())
    val journals by c.repo.journals.collectAsStateWithLifecycle(initialValue = emptyList())
    val journalCounts by c.repo.journalCounts.collectAsStateWithLifecycle(initialValue = emptyList())
    var range by rememberSaveable { mutableStateOf(Range.QUARTER) }
    val today = LocalDate.now()

    Scaffold(topBar = { TopAppBar(title = { Text("Insights", fontWeight = FontWeight.SemiBold) }) }) { padding ->
        val all = stats
        if (all == null) return@Scaffold
        if (all.isEmpty()) {
            EmptyState(Icons.Outlined.Insights, "Nothing to show yet", "Write a few entries and your habits, moods and streaks will show up here.", Modifier.padding(padding))
            return@Scaffold
        }
        val fromDay = range.days?.let { today.toEpochDay() - it + 1 } ?: all.minOf { it.epochDay }
        val inRange = remember(all, range) { all.filter { it.epochDay >= fromDay } }
        val allDays = remember(all) { all.map { it.epochDay }.toSet() }
        val streaks = remember(allDays) { Insights.streaks(allDays, today.toEpochDay()) }
        val totalWords = inRange.sumOf { it.words }
        val perDay = remember(all) { Insights.wordsPerDay(all) }
        val weekStart = weekStartOf(settings)

        Column(Modifier.padding(padding).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 32.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Range.entries.forEach { r -> FilterChip(range == r, { range = r }, label = { Text(r.label) }) }
            }

            Column(Modifier.padding(top = 12.dp)) {
                StatGrid(
                    listOf(
                        { m -> StatTile("Current streak", Fmt.count(streaks.current, "day"), m, sub = if (streaks.current > 0) "keep it going" else "write today to start one", accent = if (streaks.current > 0) MaterialTheme.colorScheme.primary else null) },
                        { m -> StatTile("Longest streak", Fmt.count(streaks.longest, "day"), m, sub = "of ${Fmt.count(streaks.writingDays, "writing day")}") },
                        { m -> StatTile("Entries", "${inRange.size}", m, sub = range.label.lowercase().let { if (range == Range.ALL) "all time" else "in the last $it" }) },
                        { m -> StatTile("Words", Fmt.words(totalWords), m, sub = if (inRange.isEmpty()) null else "${totalWords / inRange.size} per entry") },
                    ),
                )
            }

            SectionTitle("Writing days")
            AppCard(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val earliestDay = remember(all) { all.minOfOrNull { it.epochDay } ?: today.toEpochDay() }
                    val heatmapWeeks = remember(earliestDay, today) {
                        val days = (today.toEpochDay() - earliestDay).coerceAtLeast(0)
                        ((days + 6) / 7 + 2).coerceIn(26, 520).toInt()
                    }
                    HeatmapChart(perDay, today, weeks = heatmapWeeks, weekStart = weekStart)
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            "Scroll back for history",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        HeatLegend()
                    }
                }
            }

            val rated = inRange.filter { it.mood in 1..5 }
            SectionTitle("Mood")
            AppCard(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (rated.isEmpty()) Text("Add a mood to your entries (the smiley in the editor) to see how you've been feeling.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    else {
                        val series = Insights.smooth(Insights.moodSeries(inRange, fromDay, today.toEpochDay()), window = if (range == Range.MONTH) 3 else 7)
                        val avg = Insights.averageMood(inRange)!!
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            MoodIcon(avg.toInt().coerceIn(1, 5), size = 28.dp)
                            Column {
                                Text("Average: ${MOOD_NAMES[Math.round(avg).toInt().coerceIn(1, 5)]}", fontWeight = FontWeight.SemiBold)
                                Text("%.1f out of 5 across ${Fmt.count(rated.size, "rated entry").replace("entrys", "entries")}".format(avg), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        MoodLineChart(series, fromDay, today.toEpochDay())
                        val dist = Insights.moodDistribution(inRange)
                        val max = dist.max().coerceAtLeast(1)
                        for (level in 5 downTo 1) HBar(MOOD_NAMES[level], dist[level - 1], max, "${dist[level - 1]}", moodColor(level))
                    }
                }
            }

            SectionTitle("When you write")
            AppCard(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    val byWeekday = Insights.byWeekday(inRange)
                    // Monday-first counts, shown starting on the user's first day of the week
                    val order = (0 until 7).map { (weekStart.value - 1 + it) % 7 }
                    ColumnBars(order.map { java.time.DayOfWeek.of(it + 1).getDisplayName(TextStyle.SHORT, Locale.getDefault()) }, order.map { byWeekday[it] })
                    val byTime = Insights.byTimeOfDay(inRange)
                    val max = byTime.values.maxOrNull()?.coerceAtLeast(1) ?: 1
                    TimeOfDay.entries.forEach { t -> HBar(t.label, byTime[t] ?: 0, max, "${byTime[t] ?: 0}", MaterialTheme.colorScheme.secondary) }
                }
            }

            if (tagCounts.isNotEmpty()) {
                SectionTitle("Most-used tags")
                AppCard(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(14.dp)) {
                        val max = tagCounts.first().count
                        tagCounts.take(8).forEach { t ->
                            HBar("#${t.tag}", t.count, max, "${t.count}", MaterialTheme.colorScheme.tertiary, Modifier.clickable { onOpenTag(t.tag) })
                        }
                    }
                }
            }

            if (journals.size > 1) {
                SectionTitle("Journals")
                AppCard(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(14.dp)) {
                        val counts = journalCounts.associate { it.journalId to it.count }
                        val max = counts.values.maxOrNull() ?: 1
                        journals.forEach { j -> HBar(j.name, counts[j.id] ?: 0, max, "${counts[j.id] ?: 0}", Color(j.color)) }
                    }
                }
            }
        }
    }
}
