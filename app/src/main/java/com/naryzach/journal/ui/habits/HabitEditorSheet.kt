package com.naryzach.journal.ui.habits

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.naryzach.journal.data.HabitRepository
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitType
import com.naryzach.journal.ui.components.AppCard
import java.util.UUID

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HabitEditorSheet(
    habit: HabitEntity? = null,
    onSave: (HabitEntity) -> Unit,
    onDismiss: () -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var name by remember { mutableStateOf(habit?.name.orEmpty()) }
    var color by remember { mutableIntStateOf(habit?.color ?: HabitRepository.HABIT_COLORS.first()) }
    var icon by remember { mutableStateOf(habit?.icon ?: "✓") }

    // Habit type (Simple view: Check-off vs Numeric target)
    var type by remember { mutableIntStateOf(habit?.type ?: HabitType.YES_NO) }
    var targetValueText by remember { mutableStateOf(habit?.targetValue?.let { if (it % 1.0 == 0.0) it.toInt().toString() else it.toString() } ?: "8") }
    var unit by remember { mutableStateOf(habit?.unit.orEmpty()) }

    // Filled in from the journal: checked off by writing an entry (yes/no) or counted in words (numeric)
    var journalLinked by remember { mutableStateOf(habit?.journalLinked ?: false) }
    fun linkToJournal(on: Boolean) {
        journalLinked = on
        if (on && type == HabitType.NUMERIC) {
            unit = "words"
            if (habit == null && targetValueText == "8") targetValueText = "200" // 8 is the water-glasses default; a day's writing is more
        }
    }

    // Advanced / Collapsed options
    var showAdvanced by remember { mutableStateOf(habit != null && (habit.frequencyType != FrequencyType.EVERY_DAY || habit.description.isNotEmpty() || habit.reminderTime != null)) }
    var frequencyType by remember { mutableIntStateOf(habit?.frequencyType ?: FrequencyType.EVERY_DAY) }
    var daysOfWeek by remember { mutableIntStateOf(habit?.daysOfWeek ?: 127) }
    var targetDaysPerWeek by remember { mutableIntStateOf(habit?.targetDaysPerWeek ?: 5) }
    var description by remember { mutableStateOf(habit?.description.orEmpty()) }
    var reminderEnabled by remember { mutableStateOf(habit?.reminderTime != null) }
    var reminderTime by remember { mutableStateOf(habit?.reminderTime ?: "09:00") }
    var showTimePicker by remember { mutableStateOf(false) }

    val context = LocalContext.current
    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) {}

    val daysLetters = listOf("M", "T", "W", "T", "F", "S", "S")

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
            Text(
                text = if (habit == null) "New habit" else "Edit habit",
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.SemiBold,
            )

            // 1. Habit name
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Habit name") },
                placeholder = { Text("e.g. Meditate, Drink water, Read") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )

            // 2. Color picker
            Text("Color", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            Row(
                Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                HabitRepository.HABIT_COLORS.forEach { c ->
                    val isSelected = color == c
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(CircleShape)
                            .background(Color(c))
                            .clickable { color = c }
                            .then(
                                if (isSelected) Modifier.border(2.5.dp, MaterialTheme.colorScheme.onSurface, CircleShape)
                                else Modifier
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (isSelected) {
                            Icon(Icons.Filled.Check, null, Modifier.size(18.dp), tint = Color.White)
                        }
                    }
                }
            }

            // 3. Icon / Emoji picker
            Text("Icon", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            Row(
                Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                HabitRepository.DEFAULT_ICONS.forEach { ic ->
                    val isSelected = icon == ic
                    Box(
                        modifier = Modifier
                            .size(40.dp)
                            .clip(CircleShape)
                            .background(
                                if (isSelected) Color(color).copy(alpha = 0.25f)
                                else MaterialTheme.colorScheme.surfaceContainer
                            )
                            .clickable { icon = ic }
                            .then(
                                if (isSelected) Modifier.border(2.dp, Color(color), CircleShape)
                                else Modifier
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(ic, fontSize = 20.sp)
                    }
                }
            }

            // 4. Habit Type (Simple: Check-off vs Numeric)
            Text("Type of tracking", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(
                    selected = type == HabitType.YES_NO,
                    onClick = { type = HabitType.YES_NO },
                    label = { Text("Yes / No Check-off", maxLines = 1, softWrap = false) },
                )
                FilterChip(
                    selected = type == HabitType.NUMERIC,
                    onClick = {
                        type = HabitType.NUMERIC
                        if (journalLinked) linkToJournal(true) else if (unit.isBlank()) unit = "times"
                    },
                    label = { Text("Numeric Target", maxLines = 1, softWrap = false) },
                )
            }

            // Numeric target inputs when numeric type is active
            if (type == HabitType.NUMERIC) {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    OutlinedTextField(
                        value = targetValueText,
                        onValueChange = { targetValueText = it },
                        label = { Text(if (journalLinked) "Words per day" else "Daily target") },
                        placeholder = { Text(if (journalLinked) "200" else "8") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    OutlinedTextField(
                        value = if (journalLinked) "words" else unit,
                        onValueChange = { unit = it },
                        label = { Text("Unit") },
                        placeholder = { Text("glasses, min, pages") },
                        singleLine = true,
                        enabled = !journalLinked,
                        modifier = Modifier.weight(1.5f),
                    )
                }
            }

            // Quiet link to the journal: no card, no heading, just one row
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .clickable { linkToJournal(!journalLinked) }
                    .padding(vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Icon(
                    Icons.Filled.Edit, null, Modifier.size(20.dp),
                    tint = if (journalLinked) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Column(Modifier.weight(1f)) {
                    Text("Fill in from my journaling")
                    Text(
                        when {
                            !journalLinked -> "Let writing in the journal complete this habit for you"
                            type == HabitType.NUMERIC -> "Counts the words you write each day toward the target"
                            else -> "Checked off on any day you write an entry"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Switch(checked = journalLinked, onCheckedChange = { linkToJournal(it) })
            }

            // 5. Expandable / Collapsed Menu for Finer Resolution
            AppCard(
                color = MaterialTheme.colorScheme.surfaceContainerLow,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { showAdvanced = !showAdvanced },
            ) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column {
                        Text("Custom schedule & details", fontWeight = FontWeight.SemiBold)
                        Text(
                            when {
                                frequencyType == FrequencyType.EVERY_DAY -> "Every day"
                                frequencyType == FrequencyType.SPECIFIC_DAYS -> "Specific days of week"
                                else -> "$targetDaysPerWeek days per week"
                            } + if (reminderEnabled) " • Remind at $reminderTime" else "",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Icon(
                        imageVector = if (showAdvanced) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                        contentDescription = if (showAdvanced) "Collapse" else "Expand",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            AnimatedVisibility(
                visible = showAdvanced,
                enter = expandVertically() + fadeIn(),
                exit = shrinkVertically() + fadeOut(),
            ) {
                Column(
                    Modifier
                        .fillMaxWidth()
                        .padding(top = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    // Schedule Frequency Selection
                    Text("Schedule", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        FilterChip(
                            selected = frequencyType == FrequencyType.EVERY_DAY,
                            onClick = { frequencyType = FrequencyType.EVERY_DAY },
                            label = { Text("Every day", maxLines = 1, softWrap = false) },
                        )
                        FilterChip(
                            selected = frequencyType == FrequencyType.SPECIFIC_DAYS,
                            onClick = { frequencyType = FrequencyType.SPECIFIC_DAYS },
                            label = { Text("Specific days", maxLines = 1, softWrap = false) },
                        )
                        FilterChip(
                            selected = frequencyType == FrequencyType.DAYS_PER_WEEK,
                            onClick = { frequencyType = FrequencyType.DAYS_PER_WEEK },
                            label = { Text("Days per week", maxLines = 1, softWrap = false) },
                        )
                    }

                    // If Specific days: 7 day chips
                    if (frequencyType == FrequencyType.SPECIFIC_DAYS) {
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            daysLetters.forEachIndexed { index, letter ->
                                val bit = 1 shl index
                                val isSelected = (daysOfWeek and bit) != 0
                                Box(
                                    modifier = Modifier
                                        .size(38.dp)
                                        .clip(CircleShape)
                                        .background(
                                            if (isSelected) Color(color)
                                            else MaterialTheme.colorScheme.surfaceContainerHighest
                                        )
                                        .clickable {
                                            daysOfWeek = if (isSelected) {
                                                // Keep at least one day selected
                                                if (Integer.bitCount(daysOfWeek) > 1) daysOfWeek and bit.inv() else daysOfWeek
                                            } else {
                                                daysOfWeek or bit
                                            }
                                        },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        letter,
                                        fontWeight = FontWeight.Bold,
                                        color = if (isSelected) Color.White else MaterialTheme.colorScheme.onSurface,
                                    )
                                }
                            }
                        }
                    }

                    // If Days per week: selector
                    if (frequencyType == FrequencyType.DAYS_PER_WEEK) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Text("Target days per week:", style = MaterialTheme.typography.bodyMedium)
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                (1..7).forEach { num ->
                                    val isSelected = targetDaysPerWeek == num
                                    Box(
                                        modifier = Modifier
                                            .size(32.dp)
                                            .clip(CircleShape)
                                            .background(
                                                if (isSelected) Color(color)
                                                else MaterialTheme.colorScheme.surfaceContainerHighest
                                            )
                                            .clickable { targetDaysPerWeek = num },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            num.toString(),
                                            style = MaterialTheme.typography.labelMedium,
                                            fontWeight = FontWeight.Bold,
                                            color = if (isSelected) Color.White else MaterialTheme.colorScheme.onSurface,
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // Description / Motivation
                    OutlinedTextField(
                        value = description,
                        onValueChange = { description = it },
                        label = { Text("Description / Motivation (optional)") },
                        placeholder = { Text("Why do you want to build this habit?") },
                        modifier = Modifier.fillMaxWidth(),
                        maxLines = 3,
                    )

                    // Daily Reminder Toggle
                    AppCard(
                        color = MaterialTheme.colorScheme.surfaceContainer,
                    ) {
                        Column(Modifier.fillMaxWidth().padding(12.dp)) {
                            Row(
                                Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(Icons.Filled.AccessTime, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                                    Column {
                                        Text("Daily reminder")
                                        if (reminderEnabled) {
                                            Text(
                                                "At $reminderTime",
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.primary,
                                                modifier = Modifier.clickable { showTimePicker = true },
                                            )
                                        }
                                    }
                                }
                                Switch(
                                    checked = reminderEnabled,
                                    onCheckedChange = {
                                        reminderEnabled = it
                                        if (it) {
                                            if (reminderTime.isEmpty()) reminderTime = "09:00"
                                            if (Build.VERSION.SDK_INT >= 33 &&
                                                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                                            ) {
                                                permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                                            }
                                        }
                                    },
                                )
                            }
                            val notifBlocked = reminderEnabled && (
                                if (Build.VERSION.SDK_INT >= 33) {
                                    ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                                } else {
                                    !NotificationManagerCompat.from(context).areNotificationsEnabled()
                                }
                            )
                            if (notifBlocked) {
                                Spacer(Modifier.height(6.dp))
                                Text(
                                    "Notifications are blocked in system settings. Tap to allow.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.error,
                                    modifier = Modifier.clickable {
                                        if (Build.VERSION.SDK_INT >= 33) {
                                            permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                                        } else {
                                            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                                            }
                                            context.startActivity(intent)
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
            }

            // Buttons
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(onClick = onDismiss) {
                    Text("Cancel", maxLines = 1, softWrap = false)
                }
                Spacer(Modifier.width(8.dp))
                Button(
                    onClick = {
                        val parsedTarget = targetValueText.toDoubleOrNull() ?: 1.0
                        val target = if (type == HabitType.YES_NO) 1.0 else parsedTarget.coerceAtLeast(1.0)
                        val entity = HabitEntity(
                            id = habit?.id ?: UUID.randomUUID().toString(),
                            name = name.trim(),
                            description = description.trim(),
                            color = color,
                            icon = icon,
                            type = type,
                            targetValue = target,
                            unit = if (type == HabitType.NUMERIC) (if (journalLinked) "words" else unit.trim()) else "",
                            frequencyType = frequencyType,
                            daysOfWeek = if (frequencyType == FrequencyType.SPECIFIC_DAYS) daysOfWeek else 127,
                            targetDaysPerWeek = if (frequencyType == FrequencyType.DAYS_PER_WEEK) targetDaysPerWeek else 7,
                            reminderTime = if (reminderEnabled) reminderTime else null,
                            archived = habit?.archived ?: false,
                            sortOrder = habit?.sortOrder ?: 0,
                            createdAt = habit?.createdAt ?: System.currentTimeMillis(),
                            journalLinked = journalLinked,
                        )
                        onSave(entity)
                    },
                    enabled = name.isNotBlank(),
                ) {
                    Text("Save habit", maxLines = 1, softWrap = false)
                }
            }
        }
    }

    if (showTimePicker) {
        val initialParts = reminderTime.split(":").mapNotNull { it.toIntOrNull() }
        val initHour = initialParts.getOrNull(0) ?: 9
        val initMin = initialParts.getOrNull(1) ?: 0
        val timePickerState = rememberTimePickerState(initHour, initMin, is24Hour = false)

        androidx.compose.material3.AlertDialog(
            onDismissRequest = { showTimePicker = false },
            confirmButton = {
                TextButton(onClick = {
                    val h = timePickerState.hour.toString().padStart(2, '0')
                    val m = timePickerState.minute.toString().padStart(2, '0')
                    reminderTime = "$h:$m"
                    showTimePicker = false
                }) { Text("OK", maxLines = 1, softWrap = false) }
            },
            dismissButton = {
                TextButton(onClick = { showTimePicker = false }) { Text("Cancel", maxLines = 1, softWrap = false) }
            },
            text = { TimePicker(state = timePickerState) },
        )
    }
}
