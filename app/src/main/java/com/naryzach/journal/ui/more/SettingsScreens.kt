package com.naryzach.journal.ui.more

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.DeleteForever
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.RestoreFromTrash
import androidx.compose.material.icons.outlined.Person
import androidx.compose.foundation.layout.width
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.core.EntryTemplate
import com.naryzach.journal.core.TagNames
import com.naryzach.journal.data.JournalRepository
import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.PersonCount
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.data.settings.TextSize
import com.naryzach.journal.data.settings.ThemeMode
import com.naryzach.journal.ui.components.AppCard
import com.naryzach.journal.ui.components.ColorDot
import com.naryzach.journal.ui.components.ConfirmDialog
import com.naryzach.journal.ui.components.EmptyState
import com.naryzach.journal.ui.components.EntryCard
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.OptionRow
import com.naryzach.journal.ui.components.SectionTitle
import com.naryzach.journal.ui.components.SettingRow
import com.naryzach.journal.ui.components.SwitchRow
import com.naryzach.journal.ui.components.TextInputDialog
import com.naryzach.journal.ui.components.TimePickerDialog
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.theme.writing
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Page(title: String, onBack: () -> Unit, actions: @Composable () -> Unit = {}, fab: @Composable () -> Unit = {}, content: @Composable () -> Unit) {
    Scaffold(
        topBar = { TopAppBar(title = { Text(title) }, navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } }, actions = { actions() }) },
        floatingActionButton = fab,
    ) { padding -> Box(Modifier.padding(padding).fillMaxSize()) { content() } }
}

// ======================================================================================== appearance ===

@Composable
fun AppearanceScreen(onBack: () -> Unit) {
    val c = container()
    val scope = rememberCoroutineScope()
    val s by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
    val journals by c.repo.journals.collectAsStateWithLifecycle(initialValue = emptyList())
    var weekMenu by remember { mutableStateOf(false) }
    var journalMenu by remember { mutableStateOf(false) }
    fun update(t: (AppSettings) -> AppSettings) { scope.launch { c.settings.update(t) } }

    Page("Appearance & writing", onBack) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp)) {
            SectionTitle("Theme")
            ThemeMode.entries.forEach { m -> OptionRow(s.theme == m, m.label) { update { it.copy(theme = m) } } }

            SectionTitle("Writing text")
            TextSize.entries.forEach { t -> OptionRow(s.textSize == t, t.label) { update { it.copy(textSize = t) } } }
            SwitchRow("Serif font", s.serif, "Reads like a printed book. Off uses the phone's normal font.") { v -> update { it.copy(serif = v) } }
            AppCard(Modifier.fillMaxWidth().padding(top = 8.dp)) {
                val w = MaterialTheme.writing
                Text(
                    "The quick brown fox jumps over the lazy dog. Today was a good day.", Modifier.padding(16.dp),
                    style = MaterialTheme.typography.bodyLarge.copy(fontFamily = w.family, fontSize = MaterialTheme.typography.bodyLarge.fontSize * 1.06f * w.scale, lineHeight = MaterialTheme.typography.bodyLarge.lineHeight * 1.12f * w.scale),
                )
            }

            SectionTitle("Entries")
            SettingRow(
                "New entries go in", journals.firstOrNull { it.id == s.defaultJournalId }?.name ?: journals.firstOrNull()?.name ?: "Journal", onClick = { journalMenu = true },
                trailing = {
                    DropdownMenu(journalMenu, { journalMenu = false }) {
                        journals.forEach { j -> DropdownMenuItem(text = { Text(j.name) }, leadingIcon = { ColorDot(Color(j.color)) }, onClick = { journalMenu = false; update { it.copy(defaultJournalId = j.id) } }) }
                    }
                },
            )
            SettingRow(
                "Week starts on",
                if (s.weekStart == 0) "Follow the phone" else DayOfWeek.of(s.weekStart).getDisplayName(TextStyle.FULL, Locale.getDefault()), onClick = { weekMenu = true },
                trailing = {
                    DropdownMenu(weekMenu, { weekMenu = false }) {
                        DropdownMenuItem(text = { Text("Follow the phone") }, onClick = { weekMenu = false; update { it.copy(weekStart = 0) } })
                        listOf(DayOfWeek.MONDAY, DayOfWeek.SUNDAY, DayOfWeek.SATURDAY).forEach { d ->
                            DropdownMenuItem(text = { Text(d.getDisplayName(TextStyle.FULL, Locale.getDefault())) }, onClick = { weekMenu = false; update { it.copy(weekStart = d.value) } })
                        }
                    }
                },
            )
            SwitchRow("Show a writing prompt on the timeline", s.showPrompts) { v -> update { it.copy(showPrompts = v) } }
            SwitchRow(
                "Add the weather with a location", s.weatherLookup,
                "When you add a location to an entry, its coordinates are sent to Open-Meteo (open-meteo.com) to look up the weather. Nothing else leaves the phone.",
            ) { v -> update { it.copy(weatherLookup = v) } }
        }
    }
}

// ========================================================================================== reminder ===

@Composable
fun ReminderScreen(onBack: () -> Unit) {
    val c = container()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val s by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
    var timePicker by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    fun update(t: (AppSettings) -> AppSettings) { scope.launch { c.settings.update(t) } }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) update { it.copy(reminderEnabled = true) } else notice = "Notifications are blocked for Journal. Allow them in Android settings to get reminders."
    }
    fun enable() {
        com.naryzach.journal.notify.ReminderReceiver.ensureChannel(context)
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            permission.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else update { it.copy(reminderEnabled = true) }
    }

    Page("Reminders", onBack) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp)) {
            SectionTitle("Writing reminder")
            SwitchRow("Remind me to write", s.reminderEnabled, "A quiet notification with a writing prompt. It never shows what's in your journal.") { on ->
                notice = null
                if (on) enable() else update { it.copy(reminderEnabled = false) }
            }
            notice?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
            if (s.reminderEnabled) {
                SettingRow("Time", LocalTime.of(s.reminderHour, s.reminderMinute).format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)), onClick = { timePicker = true })
                SectionTitle("On these days")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DayOfWeek.entries.forEach { d ->
                        val bit = 1 shl (d.value - 1)
                        val on = s.reminderDays and bit != 0
                        FilterChip(on, { update { it.copy(reminderDays = if (on) it.reminderDays and bit.inv() else it.reminderDays or bit) } }, label = { Text(d.getDisplayName(TextStyle.NARROW, Locale.getDefault())) })
                    }
                }
                SwitchRow("Skip it if I've already written today", s.reminderSkipIfWritten) { v -> update { it.copy(reminderSkipIfWritten = v) } }
                Text(
                    "Android may deliver reminders a few minutes late when the phone is idle to save battery.",
                    Modifier.padding(top = 8.dp), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            Spacer(Modifier.height(16.dp))
            SectionTitle("Habit reminders")

            val habits by c.habits.activeHabits.collectAsStateWithLifecycle(initialValue = emptyList())
            val habitsWithReminders = remember(habits) { habits.filter { it.reminderTime != null } }
            var habitNotice by remember { mutableStateOf<String?>(null) }

            AppCard(
                color = MaterialTheme.colorScheme.surfaceContainer,
                modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
            ) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        if (habitsWithReminders.isNotEmpty()) "${habitsWithReminders.size} habits scheduled with daily reminders"
                        else "No habit reminders scheduled",
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.SemiBold,
                    )
                    if (habitsWithReminders.isNotEmpty()) {
                        Text(
                            habitsWithReminders.joinToString(", ") { "${it.icon} ${it.name} (${it.reminderTime})" },
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    } else {
                        Text(
                            "You can set reminder times when creating or editing individual habits.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Row(
                        Modifier.fillMaxWidth().padding(top = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Button(
                            onClick = {
                                com.naryzach.journal.notify.HabitReminderScheduler.ensureChannel(context)
                                if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                    permission.launch(Manifest.permission.POST_NOTIFICATIONS)
                                }
                                scope.launch {
                                    c.habitReminders.rescheduleAll()
                                    habitNotice = "All ${habitsWithReminders.size} habit reminders primed & synced with system alarms!"
                                }
                            },
                            modifier = Modifier.weight(1f),
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                        ) {
                            Text("Prime all reminders", style = MaterialTheme.typography.labelMedium)
                        }
                        if (habitsWithReminders.isNotEmpty()) {
                            OutlinedButton(
                                onClick = {
                                    com.naryzach.journal.notify.HabitReminderScheduler.ensureChannel(context)
                                    if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                        permission.launch(Manifest.permission.POST_NOTIFICATIONS)
                                    }
                                    val shown = c.habitReminders.postNotification(habitsWithReminders.first())
                                    habitNotice = if (shown) "Test alert sent for '${habitsWithReminders.first().name}'!"
                                    else "Nothing was shown because notifications are off for Journal. Allow them, then try again."
                                },
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                            ) {
                                Text("Test alert", style = MaterialTheme.typography.labelMedium)
                            }
                        }
                    }
                    habitNotice?.let { msg ->
                        Text(msg, color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Medium)
                    }
                }
            }
        }
    }
    if (timePicker) TimePickerDialog(s.reminderHour, s.reminderMinute, onPick = { h, m -> update { it.copy(reminderHour = h, reminderMinute = m) }; timePicker = false }, onDismiss = { timePicker = false })
}

// =========================================================================================== journals ===

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun JournalsScreen(onBack: () -> Unit) {
    val c = container()
    val scope = rememberCoroutineScope()
    val journals by c.repo.journals.collectAsStateWithLifecycle(initialValue = emptyList())
    val counts by c.repo.journalCounts.collectAsStateWithLifecycle(initialValue = emptyList())
    val s by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
    var editing by remember { mutableStateOf<JournalEntity?>(null) }
    var adding by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<JournalEntity?>(null) }

    Page("Journals", onBack, fab = { FloatingActionButton({ adding = true }) { Icon(Icons.Filled.Add, "New journal") } }) {
        LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item { Text("Keep different parts of your life apart: a personal journal, work, dreams, a trip.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(journals, key = { it.id }) { j ->
                val n = counts.firstOrNull { it.journalId == j.id }?.count ?: 0
                AppCard(Modifier.fillMaxWidth(), onClick = { editing = j }) {
                    Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        ColorDot(Color(j.color), size = 16.dp)
                        Column(Modifier.weight(1f)) {
                            Text(j.name, fontWeight = FontWeight.SemiBold)
                            Text("${Fmt.count(n, "entry").replace("entrys", "entries")}" + if (j.id == s.defaultJournalId || (s.defaultJournalId.isEmpty() && j == journals.first())) "  ·  default" else "", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Icon(Icons.Filled.Edit, "Edit", tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
    }

    if (adding) JournalDialog(null, canDelete = false, onSave = { name, color, _ -> scope.launch { c.repo.createJournal(name, color) }; adding = false }, onDelete = {}, onDismiss = { adding = false })
    editing?.let { j ->
        JournalDialog(
            j, canDelete = journals.size > 1,
            onSave = { name, color, makeDefault ->
                scope.launch { c.repo.updateJournal(j.id, name, color); if (makeDefault) c.settings.update { it.copy(defaultJournalId = j.id) } }
                editing = null
            },
            onDelete = { deleting = j; editing = null }, onDismiss = { editing = null },
        )
    }
    deleting?.let { j ->
        val others = journals.filter { it.id != j.id }
        var target by remember(j.id) { mutableStateOf(others.firstOrNull()?.id) }
        val n = counts.firstOrNull { it.journalId == j.id }?.count ?: 0
        AlertDialog(
            onDismissRequest = { deleting = null }, title = { Text("Delete “${j.name}”?") },
            text = {
                Column {
                    if (n == 0) Text("It has no entries.")
                    else {
                        Text("It has ${Fmt.count(n, "entry").replace("entrys", "entries")}. What should happen to them?")
                        others.forEach { o -> OptionRow(target == o.id, "Move them to ${o.name}") { target = o.id } }
                        OptionRow(target == null, "Delete them too (can't be undone)") { target = null }
                    }
                }
            },
            confirmButton = { TextButton({ scope.launch { c.repo.deleteJournal(j.id, if (n == 0) others.first().id else target) }; deleting = null }) { Text("Delete journal", color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ deleting = null }) { Text("Cancel") } },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun JournalDialog(journal: JournalEntity?, canDelete: Boolean, onSave: (String, Int, Boolean) -> Unit, onDelete: () -> Unit, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(journal?.name ?: "") }
    var color by remember { mutableStateOf(journal?.color ?: JournalRepository.JOURNAL_COLORS[1]) }
    var makeDefault by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text(if (journal == null) "New journal" else "Edit journal") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text("Name") }, singleLine = true, modifier = Modifier.fillMaxWidth(), keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(capitalization = KeyboardCapitalization.Words))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    JournalRepository.JOURNAL_COLORS.forEach { col ->
                        Box(
                            Modifier.size(36.dp).clip(CircleShape).background(Color(col)).then(if (col == color) Modifier.border(3.dp, MaterialTheme.colorScheme.onSurface, CircleShape) else Modifier).clickable { color = col },
                            contentAlignment = Alignment.Center,
                        ) { if (col == color) Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(18.dp)) }
                    }
                }
                if (journal != null) SwitchRow("Use for new entries", makeDefault) { makeDefault = it }
                if (canDelete) TextButton(onDelete) { Icon(Icons.Filled.Delete, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.error); Text("Delete this journal", Modifier.padding(start = 6.dp), color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = { TextButton({ onSave(name, color, makeDefault) }, enabled = name.isNotBlank()) { Text("Save") } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

// ============================================================================================== tags ===

@Composable
fun TagsScreen(onBack: () -> Unit, onOpenTag: (String) -> Unit) {
    val c = container()
    val scope = rememberCoroutineScope()
    val tags by c.repo.tagCounts.collectAsStateWithLifecycle(initialValue = emptyList())
    var rename by remember { mutableStateOf<String?>(null) }
    var delete by remember { mutableStateOf<String?>(null) }
    var menuFor by remember { mutableStateOf<String?>(null) }

    Page("Tags", onBack) {
        if (tags.isEmpty()) EmptyState(Icons.Filled.Edit, "No tags yet", "Add tags like #gratitude or #travel to entries and they'll collect here.")
        else LazyColumn(contentPadding = PaddingValues(vertical = 8.dp)) {
            items(tags, key = { it.tag }) { t ->
                Row(Modifier.fillMaxWidth().clickable { onOpenTag(t.tag) }.padding(start = 20.dp, end = 4.dp, top = 4.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("#${t.tag}", Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                    Text("${t.count}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Box {
                        IconButton({ menuFor = t.tag }) { Icon(Icons.Filled.MoreVert, "Options for ${t.tag}") }
                        DropdownMenu(menuFor == t.tag, { menuFor = null }) {
                            DropdownMenuItem(text = { Text("Rename or merge") }, onClick = { menuFor = null; rename = t.tag })
                            DropdownMenuItem(text = { Text("Remove from all entries", color = MaterialTheme.colorScheme.error) }, onClick = { menuFor = null; delete = t.tag })
                        }
                    }
                }
            }
        }
    }
    rename?.let { old ->
        TextInputDialog("Rename #$old", old, "New name", onConfirm = { scope.launch { c.repo.renameTag(old, it) } }, onDismiss = { rename = null })
    }
    delete?.let { tag ->
        ConfirmDialog("Remove #$tag?", "It is taken off every entry that has it. The entries themselves stay.", "Remove", onConfirm = { scope.launch { c.repo.deleteTag(tag) } }, onDismiss = { delete = null }, destructive = true)
    }
}

@Composable
fun TagEntriesScreen(tag: String, onBack: () -> Unit, onOpenEntry: (String) -> Unit) {
    val c = container()
    val items by remember(tag) { c.repo.entries(EntryFilter(tags = setOf(tag))) }.collectAsStateWithLifecycle(initialValue = emptyList())
    Page("#$tag", onBack) {
        if (items.isEmpty()) EmptyState(Icons.Filled.Edit, "No entries", "Nothing is tagged #$tag.")
        else LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(items, key = { it.id }) { e -> EntryCard(e, e.firstPhoto?.let { c.media.file(it) }, onClick = { onOpenEntry(e.id) }) }
        }
    }
}

// ============================================================================================== people ===

@Composable
fun PeopleScreen(onBack: () -> Unit, onOpenPerson: (String) -> Unit) {
    val c = container()
    val scope = rememberCoroutineScope()
    val people by c.repo.peopleCounts.collectAsStateWithLifecycle(initialValue = emptyList())
    var rename by remember { mutableStateOf<String?>(null) }
    var delete by remember { mutableStateOf<String?>(null) }
    var menuFor by remember { mutableStateOf<String?>(null) }

    Page("People", onBack) {
        if (people.isEmpty()) EmptyState(Icons.Outlined.Person, "No people tagged yet", "Tag people in your journal entries to see everyone mentioned across your life.")
        else LazyColumn(contentPadding = PaddingValues(vertical = 8.dp)) {
            items(people, key = { it.person }) { p ->
                Row(
                    Modifier.fillMaxWidth().clickable { onOpenPerson(p.person) }.padding(start = 20.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Outlined.Person, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
                    Spacer(Modifier.width(12.dp))
                    Text(p.person, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                    Text("${p.count}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Box {
                        IconButton({ menuFor = p.person }) { Icon(Icons.Filled.MoreVert, "Options for ${p.person}") }
                        DropdownMenu(menuFor == p.person, { menuFor = null }) {
                            DropdownMenuItem(text = { Text("Rename or merge") }, onClick = { menuFor = null; rename = p.person })
                            DropdownMenuItem(text = { Text("Remove from all entries", color = MaterialTheme.colorScheme.error) }, onClick = { menuFor = null; delete = p.person })
                        }
                    }
                }
            }
        }
    }
    rename?.let { old ->
        TextInputDialog("Rename $old", old, "New name", onConfirm = { scope.launch { c.repo.renamePerson(old, it) } }, onDismiss = { rename = null })
    }
    delete?.let { person ->
        ConfirmDialog("Remove “$person” from all entries?", "Entries themselves stay, but will no longer be tagged with $person.", "Remove", onConfirm = { scope.launch { c.repo.deletePerson(person) } }, onDismiss = { delete = null }, destructive = true)
    }
}

@Composable
fun PersonFilterScreen(person: String, onBack: () -> Unit, onOpenEntry: (String) -> Unit) {
    val c = container()
    val items by remember(person) { c.repo.entries(EntryFilter(people = setOf(person))) }.collectAsStateWithLifecycle(initialValue = emptyList())
    Page(person, onBack) {
        if (items.isEmpty()) EmptyState(Icons.Outlined.Person, "No entries", "No entries mention $person.")
        else LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(items, key = { it.id }) { e -> EntryCard(e, e.firstPhoto?.let { c.media.file(it) }, onClick = { onOpenEntry(e.id) }) }
        }
    }
}

// ========================================================================================= templates ===

@Composable
fun TemplatesScreen(onBack: () -> Unit, onUse: (String) -> Unit) {
    val c = container()
    val scope = rememberCoroutineScope()
    val all by c.repo.templates.collectAsStateWithLifecycle(initialValue = emptyList())
    var editing by remember { mutableStateOf<EntryTemplate?>(null) }
    var creating by remember { mutableStateOf(false) }
    var delete by remember { mutableStateOf<EntryTemplate?>(null) }

    Page("Templates", onBack, fab = { ExtendedFloatingActionButton(onClick = { creating = true }, icon = { Icon(Icons.Filled.Add, null) }, text = { Text("New template") }) }) {
        LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item { Text("A template pre-fills the title, text and tags of a new entry. In a template, {date}, {weekday}, {time} and {year} turn into the entry's date.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(all, key = { it.id }) { t ->
                AppCard(Modifier.fillMaxWidth(), onClick = { onUse(t.id) }) {
                    Row(Modifier.padding(start = 16.dp, top = 8.dp, bottom = 8.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(t.name, fontWeight = FontWeight.SemiBold)
                            Text(com.naryzach.journal.core.Md.preview(t.body, 80), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                        }
                        TextButton({ onUse(t.id) }) { Text("Use") }
                        IconButton({ editing = t }) { Icon(Icons.Filled.Edit, "Edit template") }
                        IconButton({ delete = t }) { Icon(Icons.Filled.Delete, "Delete template") }
                    }
                }
            }
        }
    }
    if (creating) TemplateDialog(null, onSave = { scope.launch { c.repo.saveTemplate(it) }; creating = false }, onDismiss = { creating = false })
    editing?.let { t -> TemplateDialog(t, onSave = { scope.launch { c.repo.saveTemplate(it) }; editing = null }, onDismiss = { editing = null }) }
    delete?.let { t -> ConfirmDialog("Delete “${t.name}”?", "Entries you already wrote with it are not affected.", "Delete", onConfirm = { scope.launch { c.repo.deleteTemplate(t.id) } }, onDismiss = { delete = null }, destructive = true) }
}

@Composable
private fun TemplateDialog(template: EntryTemplate?, onSave: (EntryTemplate) -> Unit, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(template?.name ?: "") }
    var title by remember { mutableStateOf(template?.title ?: "") }
    var body by remember { mutableStateOf(template?.body ?: "") }
    var tags by remember { mutableStateOf(template?.tags?.joinToString(", ") ?: "") }
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text(if (template == null) "New template" else "Edit template") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text("Template name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(title, { title = it }, label = { Text("Entry title (optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(body, { body = it }, label = { Text("Text") }, modifier = Modifier.fillMaxWidth().height(180.dp))
                OutlinedTextField(tags, { tags = it }, label = { Text("Tags (comma separated)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(
                { onSave(EntryTemplate(template?.id ?: java.util.UUID.randomUUID().toString(), name.trim(), title.trim(), body, TagNames.parse(tags))) },
                enabled = name.isNotBlank() && (body.isNotBlank() || title.isNotBlank()),
            ) { Text("Save") }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

// ============================================================================================== trash ===

@Composable
fun TrashScreen(onBack: () -> Unit, onOpenEntry: (String) -> Unit) {
    val c = container()
    val scope = rememberCoroutineScope()
    val items by remember { c.repo.entries(EntryFilter(trashed = true)) }.collectAsStateWithLifecycle(initialValue = emptyList())
    var confirmEmpty by remember { mutableStateOf(false) }
    var confirmOne by remember { mutableStateOf<String?>(null) }
    val now = System.currentTimeMillis()

    Page("Trash", onBack, actions = { if (items.isNotEmpty()) TextButton({ confirmEmpty = true }) { Text("Empty") } }) {
        if (items.isEmpty()) EmptyState(Icons.Filled.DeleteForever, "The trash is empty", "Deleted entries wait here for 30 days before they're removed for good.")
        else LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items(items, key = { it.id }) { e ->
                val daysLeft = (30 - ((now - (e.deletedAt ?: now)) / 86_400_000L)).coerceIn(0, 30)
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    EntryCard(e, e.firstPhoto?.let { c.media.file(it) }, onClick = { onOpenEntry(e.id) })
                    Row(Modifier.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("$daysLeft ${if (daysLeft == 1L) "day" else "days"} left", Modifier.weight(1f), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        TextButton({ scope.launch { c.repo.restore(listOf(e.id)) } }) { Icon(Icons.Filled.RestoreFromTrash, null, Modifier.size(18.dp)); Text("Restore", Modifier.padding(start = 4.dp)) }
                        TextButton({ confirmOne = e.id }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
                    }
                }
            }
        }
    }
    if (confirmEmpty) ConfirmDialog("Empty the trash?", "${items.size} ${if (items.size == 1) "entry" else "entries"} will be deleted for good, with their photos and voice notes.", "Empty trash",
        onConfirm = { scope.launch { c.repo.emptyTrash() } }, onDismiss = { confirmEmpty = false }, destructive = true)
    confirmOne?.let { id -> ConfirmDialog("Delete forever?", "This entry will be gone for good.", "Delete", onConfirm = { scope.launch { c.repo.deleteForever(listOf(id)) } }, onDismiss = { confirmOne = null }, destructive = true) }
}

// =============================================================================================== about ===

@Composable
fun AboutScreen(onBack: () -> Unit) {
    val c = container()
    val context = LocalContext.current
    val entries by c.repo.entryCount.collectAsStateWithLifecycle(initialValue = 0)
    val media by c.repo.mediaTotals.collectAsStateWithLifecycle(initialValue = com.naryzach.journal.data.db.MediaTotals(0, 0))
    val version = remember { runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty() }
    val dbSize = remember(entries) { context.getDatabasePath("journal.db").let { if (it.exists()) it.length() else 0L } }

    Page("About", onBack) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp)) {
            Text("Journal $version", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            SectionTitle("On this phone")
            SettingRow("Entries", "$entries")
            SettingRow("Photos and voice notes", "${media.count}  ·  ${Fmt.size(media.bytes)}")
            SettingRow("Text database", Fmt.size(dbSize))
            SectionTitle("Privacy")
            Text(
                "Your journal is stored only on this phone, in the app's private storage. Nothing is sent anywhere unless you set it up: backups go to the NAS or cloud folder you choose (optionally encrypted with your own passphrase), and the weather lookup, which is off by default, sends only a location's coordinates to Open-Meteo.\n\n" +
                    "Android's own cloud backup is switched off for this app so your journal never reaches Google's servers without you choosing it. That also means a new phone starts empty until you restore from one of your backups.",
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
