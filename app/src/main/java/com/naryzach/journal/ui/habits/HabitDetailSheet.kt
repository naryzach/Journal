package com.naryzach.journal.ui.habits

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.Archive
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Today
import androidx.compose.material.icons.filled.Unarchive
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.naryzach.journal.JournalApp
import com.naryzach.journal.data.HabitProgress
import com.naryzach.journal.data.HabitRepository
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitRecordEntity
import com.naryzach.journal.data.db.HabitType
import com.naryzach.journal.ui.components.AppCard
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun HabitDetailSheet(
    progress: HabitProgress,
    records: List<HabitRecordEntity>,
    onToggleDay: (Long) -> Unit = {},
    onSetValue: (Long, Double, String) -> Unit = { _, _, _ -> },
    onEdit: () -> Unit,
    onArchive: (Boolean) -> Unit,
    onDelete: () -> Unit,
    onDismiss: () -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val habit = progress.habit
    val habitColor = Color(habit.color)

    var currentMonth by remember { mutableStateOf(YearMonth.now()) }
    var showDeleteConfirm by remember { mutableStateOf(false) }
    var editingDayEpoch by remember { mutableStateOf<Long?>(null) }

    val recordsByDay = remember(records) { records.associateBy { it.dayEpoch } }
    val completedRecords = remember(records) { records.filter { it.completed }.associateBy { it.dayEpoch } }
    val totalCompletions = completedRecords.size

    val today = LocalDate.now()
    val todayEpoch = today.toEpochDay()

    // Streak caption
    val isTodayCompleted = todayEpoch in completedRecords
    val isTodayScheduled = HabitRepository.isScheduledOn(habit, todayEpoch)
    val streakStatus = when {
        isTodayCompleted -> "Completed today"
        isTodayScheduled -> "Scheduled today"
        else -> "Rest day"
    }

    // Weekly consistency distribution
    val weekdayLetters = listOf("M", "T", "W", "T", "F", "S", "S")
    val weekdayNames = listOf("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
    val weekdayStats = remember(records) {
        val counts = (1..7).map { dayVal ->
            completedRecords.values.count {
                LocalDate.ofEpochDay(it.dayEpoch).dayOfWeek.value == dayVal
            }
        }
        val maxCount = counts.maxOrNull()?.takeIf { it > 0 } ?: 1
        (1..7).map { dayVal ->
            val c = counts[dayVal - 1]
            WeekdayStat(
                dayVal = dayVal,
                letter = weekdayLetters[dayVal - 1],
                name = weekdayNames[dayVal - 1],
                count = c,
                isBest = c > 0 && c == maxCount,
            )
        }
    }
    val maxWeekdayCompletions = weekdayStats.maxOfOrNull { it.count }?.coerceAtLeast(1) ?: 1
    val peakWeekday = weekdayStats.firstOrNull { it.isBest }

    // Numeric stats
    val totalVolume = remember(records) { records.sumOf { it.value } }
    val maxDayValue = remember(records) { records.maxOfOrNull { it.value } ?: 0.0 }
    val averagePerActiveDay = remember(records, totalCompletions) {
        if (totalCompletions > 0) totalVolume / totalCompletions else 0.0
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .verticalScroll(rememberScrollState())
                .padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            // Header: Icon + Name + Description
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Box(
                    Modifier
                        .size(56.dp)
                        .clip(CircleShape)
                        .background(habitColor.copy(alpha = 0.2f))
                        .border(2.dp, habitColor, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(habit.icon, fontSize = 28.sp)
                }
                Column(Modifier.weight(1f)) {
                    Text(habit.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    if (habit.description.isNotEmpty()) {
                        Text(habit.description, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Text(
                        when (habit.frequencyType) {
                            FrequencyType.EVERY_DAY -> "Every day"
                            FrequencyType.SPECIFIC_DAYS -> "Scheduled days"
                            else -> "${habit.targetDaysPerWeek} days / week"
                        } + if (habit.type == HabitType.NUMERIC) " • Target: ${formatVal(habit.targetValue)} ${habit.unit}" else "",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.primary,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }

            // Reminder & Test Alert Card
            AppCard(
                color = MaterialTheme.colorScheme.surfaceContainer,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        Modifier.weight(1f),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Icon(
                            Icons.Filled.AccessTime,
                            null,
                            tint = if (habit.reminderTime != null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(24.dp),
                        )
                        Column {
                            Text(
                                text = if (habit.reminderTime != null) "Daily reminder at ${habit.reminderTime}" else "No reminder scheduled",
                                style = MaterialTheme.typography.bodyMedium,
                                fontWeight = FontWeight.SemiBold,
                            )
                            Text(
                                text = if (habit.reminderTime != null) "Alarm is primed & scheduled" else "Tap 'Edit' below to add a reminder",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    val context = LocalContext.current
                    // true = shown, false = the phone isn't letting this app show notifications, null = not tried
                    var testShown by remember { mutableStateOf<Boolean?>(null) }
                    LaunchedEffect(testShown) { if (testShown != null) { delay(2500); testShown = null } }
                    Button(
                        onClick = {
                            val app = context.applicationContext as? JournalApp
                            testShown = app?.container?.habitReminders?.postNotification(habit) ?: false
                        },
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                    ) {
                        Text(
                            when (testShown) { true -> "Sent!"; false -> "Notifications off"; null -> "Test alert" },
                            style = MaterialTheme.typography.labelSmall,
                        )
                    }
                }
            }

            // Stats Grid (2 rows of 2 cards for ample breathing room)
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    StatCard(
                        title = "Current Streak",
                        value = "${progress.currentStreak}",
                        unit = if (progress.currentStreak == 1) "day" else "days",
                        subtitle = streakStatus,
                        modifier = Modifier.weight(1f),
                    )
                    StatCard(
                        title = "Best Streak",
                        value = "${progress.bestStreak}",
                        unit = if (progress.bestStreak == 1) "day" else "days",
                        subtitle = "All-time record",
                        modifier = Modifier.weight(1f),
                    )
                }
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    StatCard(
                        title = "30-Day Rate",
                        value = "${(progress.completionRate30Days * 100).toInt()}%",
                        unit = "consistency",
                        subtitle = "Last 30 days",
                        modifier = Modifier.weight(1f),
                    )
                    StatCard(
                        title = "Total Check-offs",
                        value = "$totalCompletions",
                        unit = if (totalCompletions == 1) "time" else "times",
                        subtitle = "All-time history",
                        modifier = Modifier.weight(1f),
                    )
                }
            }

            // Numeric volume & average details (when habit is numeric)
            if (habit.type == HabitType.NUMERIC) {
                AppCard(color = MaterialTheme.colorScheme.surfaceContainerLow) {
                    Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("Volume & Averages", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary, maxLines = 1, softWrap = false)
                            Text("Target: ${formatVal(habit.targetValue)} ${habit.unit}", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, softWrap = false)
                        }
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            StatCard(
                                title = "Total Logged",
                                value = formatVal(totalVolume),
                                unit = habit.unit,
                                modifier = Modifier.weight(1f),
                            )
                            StatCard(
                                title = "Daily Average",
                                value = formatVal(averagePerActiveDay),
                                unit = "${habit.unit}/day",
                                modifier = Modifier.weight(1f),
                            )
                            StatCard(
                                title = "Best Day",
                                value = formatVal(maxDayValue),
                                unit = habit.unit,
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
            }

            // Day of Week Pattern (Weekly Consistency Distribution)
            AppCard(color = MaterialTheme.colorScheme.surfaceContainerLow) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("Weekly Pattern", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, maxLines = 1, softWrap = false)
                        peakWeekday?.let {
                            if (it.count > 0) {
                                Text("Best: ${it.name}", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold, maxLines = 1, softWrap = false)
                            }
                        }
                    }

                    Row(
                        Modifier
                            .fillMaxWidth()
                            .padding(vertical = 4.dp),
                        horizontalArrangement = Arrangement.SpaceEvenly,
                    ) {
                        weekdayStats.forEach { stat ->
                            val fraction = if (maxWeekdayCompletions > 0) stat.count.toFloat() / maxWeekdayCompletions else 0f
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                modifier = Modifier.weight(1f),
                            ) {
                                Text(
                                    "${stat.count}",
                                    fontSize = 11.sp,
                                    fontWeight = if (stat.isBest) FontWeight.Bold else FontWeight.Normal,
                                    color = if (stat.isBest) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    softWrap = false,
                                )
                                Spacer(Modifier.height(4.dp))
                                Box(
                                    Modifier
                                        .width(18.dp)
                                        .height(52.dp),
                                    contentAlignment = Alignment.BottomCenter,
                                ) {
                                    Box(
                                        Modifier
                                            .width(18.dp)
                                            .height((52 * fraction).coerceAtLeast(4f).dp)
                                            .clip(RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp))
                                            .background(if (stat.isBest) habitColor else habitColor.copy(alpha = 0.35f))
                                    )
                                }
                                Spacer(Modifier.height(6.dp))
                                Text(
                                    stat.letter,
                                    fontSize = 12.sp,
                                    fontWeight = if (stat.isBest) FontWeight.Bold else FontWeight.Normal,
                                    color = if (stat.isBest) habitColor else MaterialTheme.colorScheme.onSurface,
                                    maxLines = 1,
                                    softWrap = false,
                                )
                            }
                        }
                    }
                }
            }

            // Month Heatmap Calendar Grid
            AppCard(color = MaterialTheme.colorScheme.surfaceContainerLow) {
                Column(Modifier.padding(14.dp)) {
                    val daysInMonth = currentMonth.lengthOfMonth()
                    val monthCompletions = (1..daysInMonth).count { currentMonth.atDay(it).toEpochDay() in completedRecords }
                    val monthPercent = (monthCompletions.toFloat() / daysInMonth * 100).toInt()
                    val monthVolume = if (habit.type == HabitType.NUMERIC) {
                        (1..daysInMonth).sumOf { recordsByDay[currentMonth.atDay(it).toEpochDay()]?.value ?: 0.0 }
                    } else 0.0

                    // Month Navigation Header
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        IconButton(onClick = { currentMonth = currentMonth.minusMonths(1) }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, "Previous month")
                        }
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(
                                currentMonth.format(DateTimeFormatter.ofPattern("MMMM yyyy")),
                                style = MaterialTheme.typography.titleMedium,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                softWrap = false,
                            )
                            Text(
                                if (habit.type == HabitType.NUMERIC && monthVolume > 0.0) {
                                    "$monthCompletions of $daysInMonth done ($monthPercent%) • ${formatVal(monthVolume)} ${habit.unit}"
                                } else {
                                    "$monthCompletions of $daysInMonth days completed ($monthPercent%)"
                                },
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                softWrap = false,
                            )
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            if (currentMonth != YearMonth.now()) {
                                IconButton(onClick = { currentMonth = YearMonth.now() }) {
                                    Icon(Icons.Filled.Today, "Current month", Modifier.size(20.dp))
                                }
                            }
                            IconButton(onClick = { currentMonth = currentMonth.plusMonths(1) }) {
                                Icon(Icons.AutoMirrored.Filled.ArrowForward, "Next month")
                            }
                        }
                    }

                    Spacer(Modifier.height(8.dp))

                    // Day of week headers (M, T, W, T, F, S, S)
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceAround) {
                        listOf("M", "T", "W", "T", "F", "S", "S").forEach { letter ->
                            Text(
                                letter,
                                Modifier.weight(1f),
                                textAlign = TextAlign.Center,
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }

                    Spacer(Modifier.height(6.dp))

                    // Days grid
                    val firstDayOfMonth = currentMonth.atDay(1)
                    val startOffset = firstDayOfMonth.dayOfWeek.value - 1 // 0 for Mon .. 6 for Sun
                    val totalSlots = ((startOffset + daysInMonth + 6) / 7) * 7

                    for (row in 0 until (totalSlots / 7)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceAround) {
                            for (col in 0 until 7) {
                                val dayIndex = row * 7 + col
                                val dayNum = dayIndex - startOffset + 1
                                if (dayNum in 1..daysInMonth) {
                                    val date = currentMonth.atDay(dayNum)
                                    val epochDay = date.toEpochDay()
                                    val record = recordsByDay[epochDay]
                                    val isCompleted = record?.completed == true
                                    val loggedValue = record?.value ?: 0.0
                                    val hasValue = loggedValue > 0.0
                                    val hasNotes = !record?.notes.isNullOrBlank()
                                    val isToday = date == today
                                    val isFuture = date.isAfter(today)
                                    val isScheduled = HabitRepository.isScheduledOn(habit, epochDay)

                                    Box(
                                        Modifier
                                            .weight(1f)
                                            .aspectRatio(1f)
                                            .padding(2.dp)
                                            .clip(CircleShape)
                                            .background(
                                                when {
                                                    isCompleted -> habitColor
                                                    hasValue -> habitColor.copy(alpha = 0.28f)
                                                    isToday -> MaterialTheme.colorScheme.surfaceVariant
                                                    else -> Color.Transparent
                                                }
                                            )
                                            .then(
                                                if (isToday && !isCompleted && !hasValue) Modifier.border(1.5.dp, MaterialTheme.colorScheme.primary, CircleShape)
                                                else if (isToday && hasValue && !isCompleted) Modifier.border(1.5.dp, habitColor, CircleShape)
                                                else Modifier
                                            )
                                            .combinedClickable(
                                                enabled = !isFuture,
                                                onClick = {
                                                    if (habit.type == HabitType.NUMERIC) {
                                                        editingDayEpoch = epochDay
                                                    } else {
                                                        onToggleDay(epochDay)
                                                    }
                                                },
                                                onLongClick = {
                                                    editingDayEpoch = epochDay
                                                },
                                            ),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Column(
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.Center,
                                        ) {
                                            Text(
                                                dayNum.toString(),
                                                fontSize = if (habit.type == HabitType.NUMERIC && hasValue) 11.sp else 12.sp,
                                                fontWeight = if (isToday || isCompleted || hasValue) FontWeight.Bold else FontWeight.Normal,
                                                color = when {
                                                    isCompleted -> Color.White
                                                    hasValue -> habitColor
                                                    isFuture -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.25f)
                                                    isToday -> MaterialTheme.colorScheme.primary
                                                    !isScheduled -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.35f)
                                                    else -> MaterialTheme.colorScheme.onSurface
                                                },
                                                maxLines = 1,
                                                softWrap = false,
                                            )
                                            if (habit.type == HabitType.NUMERIC && hasValue) {
                                                Text(
                                                    formatCompact(loggedValue),
                                                    fontSize = 8.5.sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                    color = if (isCompleted) Color.White.copy(alpha = 0.95f) else habitColor,
                                                    maxLines = 1,
                                                    softWrap = false,
                                                )
                                            }
                                        }

                                        // Indicator dot for notes
                                        if (hasNotes) {
                                            Box(
                                                Modifier
                                                    .align(Alignment.BottomCenter)
                                                    .padding(bottom = 3.dp)
                                                    .size(3.5.dp)
                                                    .clip(CircleShape)
                                                    .background(if (isCompleted) Color.White.copy(alpha = 0.85f) else habitColor)
                                            )
                                        }
                                    }
                                } else {
                                    Box(Modifier.weight(1f).aspectRatio(1f))
                                }
                            }
                        }
                    }

                    Spacer(Modifier.height(8.dp))
                    Text(
                        if (habit.type == HabitType.NUMERIC) {
                            "Tap any date to edit quantity & notes • Long-press for details"
                        } else {
                            "Tap any date to toggle completion • Long-press for notes"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.align(Alignment.CenterHorizontally),
                        textAlign = TextAlign.Center,
                    )
                }
            }

            // Actions: Edit and Archive in row 1, Delete in row 2 (prevents any multi-line text wrapping)
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                OutlinedButton(
                    onClick = onEdit,
                    modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                ) {
                    Icon(Icons.Filled.Edit, null, Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(
                        "Edit",
                        maxLines = 1,
                        softWrap = false,
                        style = MaterialTheme.typography.labelLarge,
                    )
                }
                OutlinedButton(
                    onClick = { onArchive(!habit.archived) },
                    modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                ) {
                    Icon(
                        if (habit.archived) Icons.Filled.Unarchive else Icons.Filled.Archive,
                        null,
                        Modifier.size(16.dp),
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        if (habit.archived) "Unarchive" else "Archive",
                        maxLines = 1,
                        softWrap = false,
                        style = MaterialTheme.typography.labelLarge,
                    )
                }
            }

            OutlinedButton(
                onClick = { showDeleteConfirm = true },
                colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.error.copy(alpha = 0.5f)),
                modifier = Modifier.fillMaxWidth(),
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
            ) {
                Icon(Icons.Filled.Delete, null, Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(
                    "Delete habit",
                    maxLines = 1,
                    softWrap = false,
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
    }

    if (showDeleteConfirm) {
        AlertDialog(
            onDismissRequest = { showDeleteConfirm = false },
            title = { Text("Delete ${habit.name}?") },
            text = { Text("All completion history for this habit will be permanently deleted.") },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDeleteConfirm = false
                        onDelete()
                    },
                    colors = androidx.compose.material3.ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
                ) { Text("Delete", maxLines = 1, softWrap = false) }
            },
            dismissButton = {
                TextButton(onClick = { showDeleteConfirm = false }) { Text("Cancel", maxLines = 1, softWrap = false) }
            },
        )
    }

    // Day Value & Notes Editor Dialog
    editingDayEpoch?.let { dayEpoch ->
        HabitDayEditorDialog(
            habit = habit,
            dayEpoch = dayEpoch,
            record = recordsByDay[dayEpoch],
            onSave = { value, notes ->
                onSetValue(dayEpoch, value, notes)
                editingDayEpoch = null
            },
            onClear = {
                onSetValue(dayEpoch, 0.0, "")
                editingDayEpoch = null
            },
            onDismiss = { editingDayEpoch = null },
        )
    }
}

@Composable
private fun HabitDayEditorDialog(
    habit: HabitEntity,
    dayEpoch: Long,
    record: HabitRecordEntity?,
    onSave: (value: Double, notes: String) -> Unit,
    onClear: () -> Unit,
    onDismiss: () -> Unit,
) {
    val date = LocalDate.ofEpochDay(dayEpoch)
    val dateStr = date.format(DateTimeFormatter.ofPattern("EEEE, MMM d"))
    val isToday = date == LocalDate.now()
    val headerDate = if (isToday) "$dateStr (Today)" else dateStr

    var valueText by remember {
        mutableStateOf(
            if (record != null && record.value > 0.0) {
                if (record.value % 1.0 == 0.0) record.value.toInt().toString() else record.value.toString()
            } else if (habit.type == HabitType.YES_NO) {
                if (record?.completed == true) "1" else "0"
            } else {
                ""
            }
        )
    }
    var notesText by remember { mutableStateOf(record?.notes ?: "") }

    val currentValue = valueText.toDoubleOrNull() ?: 0.0
    val targetVal = habit.targetValue.coerceAtLeast(1.0)
    val progressFraction = (currentValue / targetVal).toFloat().coerceIn(0f, 1f)
    val isGoalMet = habit.type == HabitType.YES_NO && currentValue >= 1.0 || (habit.type == HabitType.NUMERIC && currentValue >= habit.targetValue)
    val habitColor = Color(habit.color)

    // Stepper increments based on targetValue
    val steps = remember(habit.targetValue) {
        val t = habit.targetValue
        when {
            t >= 100 -> listOf(-25.0, -10.0, 10.0, 25.0)
            t >= 20 -> listOf(-10.0, -5.0, 5.0, 10.0)
            t >= 5 -> listOf(-5.0, -1.0, 1.0, 5.0)
            t > 1 -> listOf(-1.0, -0.5, 0.5, 1.0)
            else -> listOf(-1.0, -0.25, 0.25, 1.0)
        }
    }

    fun applyStep(delta: Double) {
        val newVal = (currentValue + delta).coerceAtLeast(0.0)
        valueText = if (newVal % 1.0 == 0.0) newVal.toInt().toString() else "%.1f".format(newVal)
    }

    fun applyPreset(valToSet: Double) {
        valueText = if (valToSet % 1.0 == 0.0) valToSet.toInt().toString() else "%.1f".format(valToSet)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(habit.icon, fontSize = 24.sp)
                Column {
                    Text(
                        headerDate,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        softWrap = false,
                    )
                    Text(
                        habit.name,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        },
        text = {
            Column(
                Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                if (habit.type == HabitType.NUMERIC) {
                    // Target and live progress
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                "Target: ${formatVal(habit.targetValue)} ${habit.unit}",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                softWrap = false,
                            )
                            Text(
                                if (isGoalMet) "Goal met!" else "${(progressFraction * 100).toInt()}%",
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.Bold,
                                color = if (isGoalMet) habitColor else MaterialTheme.colorScheme.primary,
                                maxLines = 1,
                                softWrap = false,
                            )
                        }
                        LinearProgressIndicator(
                            progress = { progressFraction },
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(8.dp)
                                .clip(RoundedCornerShape(4.dp)),
                            color = habitColor,
                            trackColor = habitColor.copy(alpha = 0.2f),
                        )
                    }

                    // Value input field
                    OutlinedTextField(
                        value = valueText,
                        onValueChange = { input ->
                            if (input.isEmpty() || input.matches(Regex("""^\d*\.?\d*$"""))) {
                                valueText = input
                            }
                        },
                        label = { Text("Logged amount (${habit.unit})") },
                        placeholder = { Text("0") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )

                    // Quick steppers
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            "Quick adjust",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            softWrap = false,
                        )
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            steps.forEach { step ->
                                val sign = if (step > 0) "+${formatCompact(step)}" else formatCompact(step)
                                OutlinedButton(
                                    onClick = { applyStep(step) },
                                    modifier = Modifier.weight(1f),
                                    contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp),
                                ) {
                                    Text(
                                        sign,
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 1,
                                        softWrap = false,
                                    )
                                }
                            }
                        }
                    }

                    // Presets
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            "Presets",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            softWrap = false,
                        )
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            OutlinedButton(
                                onClick = { applyPreset(0.0) },
                                modifier = Modifier.weight(1f),
                                contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp),
                            ) {
                                Text("Clear", maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelSmall)
                            }
                            if (habit.targetValue > 1) {
                                OutlinedButton(
                                    onClick = { applyPreset(habit.targetValue / 2.0) },
                                    modifier = Modifier.weight(1f),
                                    contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp),
                                ) {
                                    Text("50%", maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelSmall)
                                }
                            }
                            OutlinedButton(
                                onClick = { applyPreset(habit.targetValue) },
                                modifier = Modifier.weight(1f),
                                contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp),
                            ) {
                                Text("Target", maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelSmall)
                            }
                            OutlinedButton(
                                onClick = { applyPreset(habit.targetValue * 1.5) },
                                modifier = Modifier.weight(1f),
                                contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp),
                            ) {
                                Text("150%", maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelSmall)
                            }
                        }
                    }
                } else {
                    // For Yes/No habits
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        OutlinedButton(
                            onClick = { applyPreset(1.0) },
                            modifier = Modifier.weight(1f),
                            colors = if (currentValue >= 1.0) ButtonDefaults.outlinedButtonColors(containerColor = habitColor.copy(alpha = 0.2f)) else ButtonDefaults.outlinedButtonColors(),
                        ) {
                            Text("Completed", maxLines = 1, softWrap = false)
                        }
                        OutlinedButton(
                            onClick = { applyPreset(0.0) },
                            modifier = Modifier.weight(1f),
                            colors = if (currentValue == 0.0) ButtonDefaults.outlinedButtonColors(containerColor = MaterialTheme.colorScheme.surfaceVariant) else ButtonDefaults.outlinedButtonColors(),
                        ) {
                            Text("Not done", maxLines = 1, softWrap = false)
                        }
                    }
                }

                // Notes input
                OutlinedTextField(
                    value = notesText,
                    onValueChange = { notesText = it },
                    label = { Text("Notes (optional)") },
                    placeholder = { Text("Add any details or reflections...") },
                    modifier = Modifier.fillMaxWidth(),
                    minLines = 2,
                    maxLines = 4,
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val finalVal = valueText.toDoubleOrNull() ?: 0.0
                    onSave(finalVal, notesText.trim())
                },
            ) {
                Text("Save", fontWeight = FontWeight.Bold, maxLines = 1, softWrap = false)
            }
        },
        dismissButton = {
            Row {
                if (record != null) {
                    TextButton(
                        onClick = onClear,
                        colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
                    ) {
                        Text("Clear", maxLines = 1, softWrap = false)
                    }
                }
                TextButton(onClick = onDismiss) {
                    Text("Cancel", maxLines = 1, softWrap = false)
                }
            }
        },
    )
}

private data class WeekdayStat(
    val dayVal: Int,
    val letter: String,
    val name: String,
    val count: Int,
    val isBest: Boolean,
)

private fun formatVal(v: Double): String =
    if (v % 1.0 == 0.0) v.toInt().toString() else "%.1f".format(v)

private fun formatCompact(v: Double): String {
    return when {
        v >= 10000 -> "${(v / 1000).toInt()}k"
        v >= 1000 -> "%.1fk".format(v / 1000).replace(".0k", "k")
        v % 1.0 == 0.0 -> v.toInt().toString()
        else -> "%.1f".format(v)
    }
}

@Composable
private fun StatCard(
    title: String,
    value: String,
    unit: String,
    subtitle: String? = null,
    modifier: Modifier = Modifier,
) {
    AppCard(modifier = modifier, color = MaterialTheme.colorScheme.surfaceContainerLow) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                value,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
                maxLines = 1,
                softWrap = false,
            )
            Text(
                unit,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
                maxLines = 1,
                softWrap = false,
            )
            subtitle?.let {
                Spacer(Modifier.height(2.dp))
                Text(
                    it,
                    style = MaterialTheme.typography.bodySmall,
                    fontSize = 11.sp,
                    color = MaterialTheme.colorScheme.outline,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                    maxLines = 1,
                    softWrap = false,
                )
            }
            Spacer(Modifier.height(2.dp))
            Text(
                title,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.primary,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}
