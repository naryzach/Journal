package com.naryzach.journal.ui.calendar

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Today
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import com.naryzach.journal.data.HabitProgress
import com.naryzach.journal.data.db.HabitType
import kotlinx.coroutines.flow.map
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.core.EntryStat
import com.naryzach.journal.core.Insights
import com.naryzach.journal.data.EntryItem
import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.ui.components.EntryCard
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.appViewModel
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.theme.extra
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.WeekFields
import java.util.Locale

@OptIn(ExperimentalCoroutinesApi::class)
class CalendarViewModel(private val c: AppContainer) : ViewModel() {
    val selectedDay = MutableStateFlow(LocalDate.now().toEpochDay())
    val dayEntries: StateFlow<List<EntryItem>> = selectedDay.flatMapLatest { c.repo.entries(EntryFilter(dayEpoch = it, ascending = true)) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val journals: StateFlow<List<JournalEntity>> = c.repo.journals.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val settings: StateFlow<AppSettings> = c.settings.settings.stateIn(viewModelScope, SharingStarted.Eagerly, AppSettings())

    val completedHabitDays: StateFlow<Set<Long>> = c.habits.observeCompletedRecords()
        .map { records -> records.map { it.dayEpoch }.toSet() }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptySet())

    val dayHabits: StateFlow<List<HabitProgress>> = selectedDay
        .flatMapLatest { c.habits.observeHabitsForDay(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    fun toggleHabit(habit: com.naryzach.journal.data.db.HabitEntity) {
        viewModelScope.launch { c.habits.toggleHabit(habit, selectedDay.value) }
    }

    fun incrementHabit(habit: com.naryzach.journal.data.db.HabitEntity, delta: Double) {
        viewModelScope.launch { c.habits.incrementHabit(habit, selectedDay.value, delta) }
    }
}

fun weekStartOf(settings: AppSettings): DayOfWeek =
    if (settings.weekStart in 1..7) DayOfWeek.of(settings.weekStart) else WeekFields.of(Locale.getDefault()).firstDayOfWeek

private val BASE = YearMonth.of(2000, 1)
private fun pageOf(m: YearMonth) = (m.year - BASE.year) * 12 + (m.monthValue - BASE.monthValue)

private data class DayInfo(val entries: Int, val words: Int, val mood: Double?)

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun CalendarScreen(onOpenEntry: (String) -> Unit, onWriteForDay: (Long) -> Unit) {
    val vm = appViewModel { CalendarViewModel(it) }
    val c = container()
    val stats by c.stats.collectAsStateWithLifecycle()
    val selected by vm.selectedDay.collectAsStateWithLifecycle()
    val dayEntries by vm.dayEntries.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val journals by vm.journals.collectAsStateWithLifecycle()
    val completedHabitDays by vm.completedHabitDays.collectAsStateWithLifecycle()
    val dayHabits by vm.dayHabits.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val today = LocalDate.now()
    val weekStart = weekStartOf(settings)

    val byDay = remember(stats) {
        (stats ?: emptyList()).groupBy { it.epochDay }.mapValues { (_, list) ->
            val moods = list.filter { it.mood in 1..5 }
            DayInfo(list.size, list.sumOf { it.words }, moods.takeIf { it.isNotEmpty() }?.map { it.mood }?.average())
        }
    }
    val typical = remember(byDay) { Insights.typicalWords(byDay.mapValues { it.value.words }) }
    val pager = rememberPagerState(initialPage = pageOf(YearMonth.from(today))) { 12 * 100 }
    val month = BASE.plusMonths(pager.currentPage.toLong())

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(Fmt.monthYear(month.atDay(1)), fontWeight = FontWeight.SemiBold) },
                actions = {
                    IconButton({ scope.launch { pager.animateScrollToPage(pager.currentPage - 1) } }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "Previous month") }
                    IconButton({ scope.launch { pager.animateScrollToPage(pager.currentPage + 1) } }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, "Next month") }
                    IconButton({ vm.selectedDay.value = today.toEpochDay(); scope.launch { pager.animateScrollToPage(pageOf(YearMonth.from(today))) } }) { Icon(Icons.Filled.Today, "Today") }
                },
            )
        },
    ) { padding ->
        LazyColumn(Modifier.padding(padding), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                Row(Modifier.fillMaxWidth()) {
                    val names = (0 until 7).map { weekStart.plus(it.toLong()) }
                    names.forEach { d ->
                        Text(
                            d.getDisplayName(java.time.format.TextStyle.NARROW, Locale.getDefault()), Modifier.weight(1f), textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
            item {
                HorizontalPager(pager, Modifier.fillMaxWidth(), key = { it }) { page ->
                    MonthGrid(BASE.plusMonths(page.toLong()), weekStart, today, selected, byDay, typical, completedHabitDays, onSelect = { vm.selectedDay.value = it })
                }
            }
            item {
                val inMonth = byDay.filterKeys { LocalDate.ofEpochDay(it).let { d -> YearMonth.from(d) == month } }
                val habitsInMonth = completedHabitDays.count { LocalDate.ofEpochDay(it).let { d -> YearMonth.from(d) == month } }
                val habitSuffix = if (habitsInMonth > 0) "  ·  $habitsInMonth habit days" else ""
                Text(
                    if (inMonth.isEmpty() && habitsInMonth == 0) "No entries this month"
                    else if (inMonth.isEmpty()) "$habitsInMonth habit days"
                    else "${Fmt.count(inMonth.values.sumOf { it.entries }, "entry").replace("entrys", "entries")} on ${Fmt.count(inMonth.size, "day")}  ·  ${Fmt.words(inMonth.values.sumOf { it.words })} words$habitSuffix",
                    style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp),
                )
            }
            item {
                Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(Fmt.relativeDay(LocalDate.ofEpochDay(selected)), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                    OutlinedButton({ onWriteForDay(selected) }) { Icon(Icons.Filled.Edit, null, Modifier.size(18.dp)); Text("Write", Modifier.padding(start = 6.dp)) }
                }
            }
            if (dayHabits.isNotEmpty()) item {
                val completedCount = dayHabits.count { it.isCompleted }
                Card(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
                ) {
                    Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Box(
                                    Modifier.size(8.dp).clip(CircleShape).background(Color(0xFF10B981))
                                )
                                Text(
                                    "Habits",
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold,
                                )
                            }
                            Text(
                                "$completedCount of ${dayHabits.size} completed",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }

                        dayHabits.forEach { hp ->
                            val habit = hp.habit
                            val isDone = hp.isCompleted
                            val habitColor = Color(habit.color)
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(if (isDone) habitColor.copy(alpha = 0.12f) else MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.4f))
                                    .clickable {
                                        if (habit.type == HabitType.YES_NO) {
                                            vm.toggleHabit(habit)
                                        }
                                    }
                                    .padding(horizontal = 10.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                Text(habit.icon, fontSize = 18.sp)
                                Column(Modifier.weight(1f)) {
                                    Text(
                                        habit.name,
                                        style = MaterialTheme.typography.bodyMedium,
                                        fontWeight = FontWeight.Medium,
                                    )
                                    if (habit.type == HabitType.NUMERIC) {
                                        val cur = hp.currentValue.let { if (it % 1.0 == 0.0) it.toInt().toString() else it.toString() }
                                        val target = habit.targetValue.let { if (it % 1.0 == 0.0) it.toInt().toString() else it.toString() }
                                        Text(
                                            "$cur / $target ${habit.unit}",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = if (isDone) habitColor else MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                                if (habit.type == HabitType.YES_NO) {
                                    Box(
                                        Modifier
                                            .size(24.dp)
                                            .clip(CircleShape)
                                            .background(if (isDone) habitColor else Color.Transparent)
                                            .border(1.5.dp, if (isDone) habitColor else MaterialTheme.colorScheme.outline, CircleShape),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        if (isDone) {
                                            Icon(Icons.Filled.Check, null, Modifier.size(16.dp), tint = Color.White)
                                        }
                                    }
                                } else {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                        Box(
                                            Modifier
                                                .size(24.dp)
                                                .clip(CircleShape)
                                                .background(MaterialTheme.colorScheme.surfaceContainerHighest)
                                                .clickable { vm.incrementHabit(habit, -1.0) },
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            Icon(Icons.Filled.Remove, null, Modifier.size(14.dp))
                                        }
                                        Box(
                                            Modifier
                                                .size(24.dp)
                                                .clip(CircleShape)
                                                .background(if (isDone) habitColor else MaterialTheme.colorScheme.primaryContainer)
                                                .clickable { vm.incrementHabit(habit, 1.0) },
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            Icon(Icons.Filled.Add, null, Modifier.size(14.dp), tint = if (isDone) Color.White else MaterialTheme.colorScheme.onPrimaryContainer)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (dayEntries.isEmpty()) item {
                Text(
                    if (selected > today.toEpochDay()) "That day hasn't happened yet." else "Nothing written on this day.",
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(vertical = 8.dp),
                )
            } else items(dayEntries, key = { it.id }) { e ->
                EntryCard(e, e.firstPhoto?.let { c.media.file(it) }, journalColor = journals.firstOrNull { it.id == e.journalId }?.let { androidx.compose.ui.graphics.Color(it.color) }.takeIf { journals.size > 1 }, onClick = { onOpenEntry(e.id) })
            }
        }
    }
}

@Composable
private fun MonthGrid(
    month: YearMonth,
    weekStart: DayOfWeek,
    today: LocalDate,
    selected: Long,
    byDay: Map<Long, DayInfo>,
    typical: Int,
    habitDays: Set<Long>,
    onSelect: (Long) -> Unit,
) {
    val heat = MaterialTheme.extra.heat
    val moods = MaterialTheme.extra.mood
    val grid = remember(month, weekStart) { Insights.monthGrid(month, weekStart) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        for (week in grid) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            for (day in week) {
                if (day == null) { Box(Modifier.weight(1f).aspectRatio(1f)); continue }
                val info = byDay[day.toEpochDay()]
                val level = if (info == null) 0 else Insights.heatLevel(info.words.coerceAtLeast(1), typical)
                val isSelected = day.toEpochDay() == selected
                val isToday = day == today
                val textColor = if (level >= 3) MaterialTheme.colorScheme.surface else MaterialTheme.colorScheme.onSurface
                Box(
                    Modifier.weight(1f).aspectRatio(1f).clip(RoundedCornerShape(12.dp))
                        .background(if (info != null) heat[level.coerceAtLeast(1)] else MaterialTheme.colorScheme.surfaceContainerLow)
                        .then(if (isSelected) Modifier.border(2.dp, MaterialTheme.colorScheme.primary, RoundedCornerShape(12.dp)) else if (isToday) Modifier.border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(12.dp)) else Modifier)
                        .clickable { onSelect(day.toEpochDay()) },
                    contentAlignment = Alignment.Center,
                ) {
                    val hasHabits = day.toEpochDay() in habitDays
                    if (hasHabits) {
                        Box(
                            Modifier
                                .align(Alignment.TopEnd)
                                .padding(top = 4.dp, end = 4.dp)
                                .size(5.dp)
                                .clip(CircleShape)
                                .background(Color(0xFF10B981))
                        )
                    }
                    Text(
                        "${day.dayOfMonth}", style = MaterialTheme.typography.bodyMedium, color = if (info != null) textColor else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = if (isToday || isSelected) FontWeight.Bold else FontWeight.Normal,
                    )
                    info?.mood?.let { m ->
                        Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp).size(6.dp).clip(CircleShape).background(moods[m.toInt().coerceIn(1, 5)]))
                    }
                }
            }
        }
    }
}
