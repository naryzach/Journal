package com.naryzach.journal.ui.habits

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.NotificationsOff
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Today
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.data.HabitProgress
import com.naryzach.journal.data.HabitRepository
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitRecordEntity
import com.naryzach.journal.data.db.HabitType
import com.naryzach.journal.ui.components.AppCard
import com.naryzach.journal.ui.components.appViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
class HabitsViewModel(private val c: AppContainer) : ViewModel() {
    private val repo: HabitRepository get() = c.habits

    val todayEpoch: Long = LocalDate.now().toEpochDay()
    val selectedDay = MutableStateFlow(todayEpoch)

    val habitsForDay: StateFlow<List<HabitProgress>> = selectedDay.flatMapLatest { day ->
        repo.observeHabitsForDay(day, todayEpoch)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())

    // 7 days surrounding the selected date for week strip
    val weekRecords: StateFlow<List<HabitRecordEntity>> = selectedDay.flatMapLatest { day ->
        val date = LocalDate.ofEpochDay(day)
        val startOfWeek = date.minusDays((date.dayOfWeek.value - 1).toLong()).toEpochDay()
        repo.observeRecordsBetween(startOfWeek, startOfWeek + 6)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())

    fun selectDay(day: Long) {
        selectedDay.value = day
    }

    fun toggleHabit(habit: HabitEntity) {
        viewModelScope.launch {
            repo.toggleHabit(habit, selectedDay.value)
        }
    }

    fun incrementHabit(habit: HabitEntity, delta: Double) {
        viewModelScope.launch {
            repo.incrementHabit(habit, selectedDay.value, delta)
        }
    }

    fun saveHabit(habit: HabitEntity) {
        viewModelScope.launch {
            repo.saveHabit(habit)
        }
    }

    fun archiveHabit(habitId: String, archived: Boolean) {
        viewModelScope.launch {
            repo.archiveHabit(habitId, archived)
        }
    }

    fun deleteHabit(habitId: String) {
        viewModelScope.launch {
            repo.deleteHabit(habitId)
        }
    }

    var notice by mutableStateOf<String?>(null)
    var isBusy by mutableStateOf(false)

    fun importLoopFile(uri: Uri) {
        viewModelScope.launch {
            isBusy = true
            notice = try {
                val report = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                    c.dataManager.importAny(
                        open = { c.appContext.contentResolver.openInputStream(uri) ?: throw com.naryzach.journal.data.io.ImportException("Couldn't open file") },
                        mode = com.naryzach.journal.data.io.ImportMode.MERGE,
                        nameHint = "habits.db",
                    )
                }
                report.summary
            } catch (e: Exception) {
                "Couldn't import: ${e.message ?: e.javaClass.simpleName}"
            }
            isBusy = false
        }
    }

    val inspectingHabitId = MutableStateFlow<String?>(null)

    val inspectingRecords: StateFlow<List<HabitRecordEntity>> = inspectingHabitId
        .flatMapLatest { id ->
            if (id == null) kotlinx.coroutines.flow.flowOf(emptyList())
            else repo.observeRecordsForHabit(id)
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())

    fun openHabitDetail(habitId: String) {
        inspectingHabitId.value = habitId
    }

    fun closeHabitDetail() {
        inspectingHabitId.value = null
    }

    fun toggleHabitOnDay(habit: HabitEntity, dayEpoch: Long) {
        viewModelScope.launch {
            repo.toggleHabit(habit, dayEpoch)
        }
    }

    fun setHabitValue(habitId: String, dayEpoch: Long, value: Double, notes: String = "") {
        viewModelScope.launch {
            repo.setHabitValue(habitId, dayEpoch, value, notes)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HabitsScreen() {
    val vm = appViewModel { HabitsViewModel(it) }
    val selectedDay by vm.selectedDay.collectAsStateWithLifecycle()
    val habits by vm.habitsForDay.collectAsStateWithLifecycle()
    val weekRecords by vm.weekRecords.collectAsStateWithLifecycle()

    var editingHabit by remember { mutableStateOf<HabitEntity?>(null) }
    var showCreateSheet by remember { mutableStateOf(false) }
    var menuExpanded by remember { mutableStateOf(false) }

    val inspectingHabitId by vm.inspectingHabitId.collectAsStateWithLifecycle()
    val inspectingRecords by vm.inspectingRecords.collectAsStateWithLifecycle()
    val inspectingProgress = habits.firstOrNull { it.habit.id == inspectingHabitId }

    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importLoopFile(uri)
    }

    val context = LocalContext.current
    var hasNotifPermission by remember {
        mutableStateOf(
            if (Build.VERSION.SDK_INT >= 33) {
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
            } else {
                NotificationManagerCompat.from(context).areNotificationsEnabled()
            }
        )
    }
    val notifPermissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        hasNotifPermission = granted
    }

    val selectedDate = LocalDate.ofEpochDay(selectedDay)
    val today = LocalDate.ofEpochDay(vm.todayEpoch)
    val isToday = selectedDay == vm.todayEpoch

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Habits", fontWeight = FontWeight.SemiBold) },
                actions = {
                    if (!isToday) {
                        SuggestionChip(
                            onClick = { vm.selectDay(vm.todayEpoch) },
                            label = { Text("Today", maxLines = 1, softWrap = false) },
                            icon = { Icon(Icons.Filled.Today, null, Modifier.size(16.dp)) },
                            modifier = Modifier.padding(end = 8.dp),
                        )
                    }
                    IconButton(onClick = { showCreateSheet = true }) {
                        Icon(Icons.Filled.Add, "Add habit")
                    }
                    IconButton(onClick = { menuExpanded = true }) {
                        Icon(Icons.Filled.MoreVert, "More options")
                    }
                    DropdownMenu(
                        expanded = menuExpanded,
                        onDismissRequest = { menuExpanded = false },
                    ) {
                        DropdownMenuItem(
                            text = { Text("Import habits (.db)") },
                            leadingIcon = { Icon(Icons.Filled.Upload, null) },
                            onClick = {
                                menuExpanded = false
                                filePicker.launch(arrayOf("*/*"))
                            },
                        )
                    }
                },
            )
        },
        floatingActionButton = {
            FloatingActionButton(
                onClick = { showCreateSheet = true },
                containerColor = MaterialTheme.colorScheme.primary,
                contentColor = MaterialTheme.colorScheme.onPrimary,
            ) {
                Icon(Icons.Filled.Add, "Add habit")
            }
        },
    ) { padding ->
        Column(
            Modifier
                .fillMaxSize()
                .padding(padding)
        ) {
            if (vm.isBusy) {
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
            vm.notice?.let { n ->
                AppCard(
                    color = MaterialTheme.colorScheme.secondaryContainer,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 6.dp)
                        .clickable { vm.notice = null },
                ) {
                    Text(
                        n,
                        Modifier.padding(12.dp),
                        color = MaterialTheme.colorScheme.onSecondaryContainer,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }
            // Week Strip / Date Navigation Bar
            WeekCalendarBar(
                selectedDate = selectedDate,
                today = today,
                weekRecords = weekRecords,
                onSelectDate = { vm.selectDay(it.toEpochDay()) },
            )

            val hasRemindersConfigured = remember(habits) { habits.any { it.habit.reminderTime != null } }
            if (hasRemindersConfigured && !hasNotifPermission) {
                AppCard(
                    color = MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.85f),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 6.dp)
                        .clickable {
                            if (Build.VERSION.SDK_INT >= 33) {
                                notifPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            } else {
                                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                                }
                                context.startActivity(intent)
                            }
                        },
                ) {
                    Row(
                        Modifier.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Icon(Icons.Filled.NotificationsOff, null, tint = MaterialTheme.colorScheme.onErrorContainer)
                        Column(Modifier.weight(1f)) {
                            Text(
                                "Habit reminders are disabled",
                                style = MaterialTheme.typography.bodyMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onErrorContainer,
                            )
                            Text(
                                "Tap to allow notifications for your scheduled habits",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onErrorContainer,
                            )
                        }
                    }
                }
            }

            // Selected date header
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = when {
                        isToday -> "Today"
                        selectedDay == vm.todayEpoch - 1 -> "Yesterday"
                        selectedDay == vm.todayEpoch + 1 -> "Tomorrow"
                        else -> selectedDate.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))
                    },
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary,
                )

                val completedCount = habits.count { it.isCompleted }
                val totalScheduled = habits.count { it.isScheduled }
                if (totalScheduled > 0) {
                    Text(
                        "$completedCount of $totalScheduled done",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }

            // Habits List
            if (habits.isEmpty()) {
                Box(
                    Modifier
                        .fillMaxSize()
                        .padding(32.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Text("🌱", fontSize = 48.sp)
                        Text(
                            "No habits tracked yet",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Text(
                            "Build good habits step by step.\nTap the button below to add your first habit.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(Modifier.height(8.dp))
                        Button(onClick = { showCreateSheet = true }) {
                            Icon(Icons.Filled.Add, null)
                            Spacer(Modifier.width(8.dp))
                            Text("Create your first habit", maxLines = 1, softWrap = false)
                        }
                        OutlinedButton(onClick = { filePicker.launch(arrayOf("*/*")) }) {
                            Icon(Icons.Filled.Upload, null, Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("Import from Loop (.db)", maxLines = 1, softWrap = false)
                        }
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 88.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    items(habits, key = { it.habit.id }) { progress ->
                        HabitItemCard(
                            progress = progress,
                            onToggle = { vm.toggleHabit(progress.habit) },
                            onIncrement = { vm.incrementHabit(progress.habit, 1.0) },
                            onDecrement = { vm.incrementHabit(progress.habit, -1.0) },
                            onClick = { vm.openHabitDetail(progress.habit.id) },
                        )
                    }
                }
            }
        }
    }

    // Sheet to inspect / view habit details & stats
    inspectingProgress?.let { prog ->
        HabitDetailSheet(
            progress = prog,
            records = inspectingRecords,
            onToggleDay = { dayEpoch -> vm.toggleHabitOnDay(prog.habit, dayEpoch) },
            onSetValue = { dayEpoch, value, notes -> vm.setHabitValue(prog.habit.id, dayEpoch, value, notes) },
            onEdit = {
                editingHabit = prog.habit
                vm.closeHabitDetail()
            },
            onArchive = { archived ->
                vm.archiveHabit(prog.habit.id, archived)
                vm.closeHabitDetail()
            },
            onDelete = {
                vm.deleteHabit(prog.habit.id)
                vm.closeHabitDetail()
            },
            onDismiss = { vm.closeHabitDetail() },
        )
    }

    // Sheet to create new habit
    if (showCreateSheet) {
        HabitEditorSheet(
            habit = null,
            onSave = {
                vm.saveHabit(it)
                showCreateSheet = false
            },
            onDismiss = { showCreateSheet = false },
        )
    }

    // Sheet to edit existing habit
    editingHabit?.let { habitToEdit ->
        HabitEditorSheet(
            habit = habitToEdit,
            onSave = {
                vm.saveHabit(it)
                editingHabit = null
            },
            onDismiss = { editingHabit = null },
        )
    }
}

@Composable
private fun WeekCalendarBar(
    selectedDate: LocalDate,
    today: LocalDate,
    weekRecords: List<HabitRecordEntity>,
    onSelectDate: (LocalDate) -> Unit,
) {
    val startOfWeek = selectedDate.minusDays((selectedDate.dayOfWeek.value - 1).toLong())
    val completedDays = remember(weekRecords) { weekRecords.filter { it.completed }.map { it.dayEpoch }.toSet() }

    AppCard(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 4.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
    ) {
        Column(Modifier.padding(vertical = 10.dp, horizontal = 8.dp)) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { onSelectDate(selectedDate.minusWeeks(1)) }, modifier = Modifier.size(32.dp)) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, "Previous week", Modifier.size(18.dp))
                }
                Text(
                    selectedDate.format(DateTimeFormatter.ofPattern("MMMM yyyy")),
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.SemiBold,
                )
                IconButton(onClick = { onSelectDate(selectedDate.plusWeeks(1)) }, modifier = Modifier.size(32.dp)) {
                    Icon(Icons.AutoMirrored.Filled.ArrowForward, "Next week", Modifier.size(18.dp))
                }
            }

            Spacer(Modifier.height(8.dp))

            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceAround,
            ) {
                val daysLetters = listOf("M", "T", "W", "T", "F", "S", "S")
                for (i in 0..6) {
                    val date = startOfWeek.plusDays(i.toLong())
                    val isSelected = date == selectedDate
                    val isToday = date == today
                    val hasCompleted = date.toEpochDay() in completedDays

                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(12.dp))
                            .background(
                                if (isSelected) MaterialTheme.colorScheme.primaryContainer
                                else Color.Transparent
                            )
                            .clickable { onSelectDate(date) }
                            .padding(vertical = 6.dp),
                    ) {
                        Text(
                            daysLetters[i],
                            style = MaterialTheme.typography.labelSmall,
                            color = if (isSelected) MaterialTheme.colorScheme.onPrimaryContainer
                            else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(4.dp))
                        Box(
                            Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .then(
                                    if (isToday && !isSelected) Modifier.border(1.5.dp, MaterialTheme.colorScheme.primary, CircleShape)
                                    else Modifier
                                ),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                date.dayOfMonth.toString(),
                                style = MaterialTheme.typography.bodyMedium,
                                fontWeight = if (isSelected || isToday) FontWeight.Bold else FontWeight.Normal,
                                color = if (isSelected) MaterialTheme.colorScheme.onPrimaryContainer
                                else if (isToday) MaterialTheme.colorScheme.primary
                                else MaterialTheme.colorScheme.onSurface,
                            )
                        }
                        Spacer(Modifier.height(4.dp))
                        // Completion indicator dot
                        Box(
                            Modifier
                                .size(5.dp)
                                .clip(CircleShape)
                                .background(
                                    if (hasCompleted) MaterialTheme.colorScheme.primary
                                    else Color.Transparent
                                )
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun HabitItemCard(
    progress: HabitProgress,
    onToggle: () -> Unit,
    onIncrement: () -> Unit,
    onDecrement: () -> Unit,
    onClick: () -> Unit,
) {
    val habit = progress.habit
    val habitColor = Color(habit.color)
    val isDone = progress.isCompleted

    val animatedColor by animateColorAsState(
        targetValue = if (isDone) habitColor else habitColor.copy(alpha = 0.15f),
        label = "habit_card_color",
    )

    AppCard(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick),
        color = MaterialTheme.colorScheme.surfaceContainer,
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            // Icon
            Box(
                Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(animatedColor)
                    .then(
                        if (isDone) Modifier
                        else Modifier.border(1.5.dp, habitColor, CircleShape)
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = habit.icon,
                    fontSize = 20.sp,
                )
            }

            // Info column
            Column(Modifier.weight(1f)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        habit.name,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                    )
                    if (progress.currentStreak > 0) {
                        Text(
                            "🔥${progress.currentStreak}",
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Bold,
                            color = Color(0xFFE65100),
                        )
                    }
                }

                // Subtitle / Target details
                if (habit.type == HabitType.NUMERIC) {
                    val cur = progress.currentValue.let { if (it % 1.0 == 0.0) it.toInt().toString() else it.toString() }
                    val target = habit.targetValue.let { if (it % 1.0 == 0.0) it.toInt().toString() else it.toString() }
                    Text(
                        "$cur / $target ${habit.unit}",
                        style = MaterialTheme.typography.bodySmall,
                        color = if (isDone) habitColor else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = if (isDone) FontWeight.SemiBold else FontWeight.Normal,
                    )
                    Spacer(Modifier.height(6.dp))
                    LinearProgressIndicator(
                        progress = { progress.progressFraction },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(6.dp)
                            .clip(RoundedCornerShape(3.dp)),
                        color = habitColor,
                        trackColor = habitColor.copy(alpha = 0.2f),
                    )
                } else {
                    val scheduleText = when (habit.frequencyType) {
                        FrequencyType.EVERY_DAY -> "Every day"
                        FrequencyType.SPECIFIC_DAYS -> "Scheduled"
                        else -> "${habit.targetDaysPerWeek}x / week"
                    }
                    Text(
                        scheduleText,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            // Right side Action: Checkbox or Numeric Stepper
            if (habit.type == HabitType.YES_NO) {
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(if (isDone) habitColor else Color.Transparent)
                        .border(
                            width = 2.dp,
                            color = if (isDone) habitColor else MaterialTheme.colorScheme.outline,
                            shape = CircleShape,
                        )
                        .clickable(onClick = onToggle),
                    contentAlignment = Alignment.Center,
                ) {
                    if (isDone) {
                        Icon(Icons.Filled.Check, null, Modifier.size(20.dp), tint = Color.White)
                    }
                }
            } else {
                // Numeric +/- stepper
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(
                        Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colorScheme.surfaceContainerHighest)
                            .clickable(onClick = onDecrement),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(Icons.Filled.Remove, "Decrease", Modifier.size(16.dp))
                    }

                    Box(
                        Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(if (isDone) habitColor else MaterialTheme.colorScheme.primaryContainer)
                            .clickable(onClick = onIncrement),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            Icons.Filled.Add,
                            "Increase",
                            Modifier.size(16.dp),
                            tint = if (isDone) Color.White else MaterialTheme.colorScheme.onPrimaryContainer,
                        )
                    }
                }
            }
        }
    }
}
