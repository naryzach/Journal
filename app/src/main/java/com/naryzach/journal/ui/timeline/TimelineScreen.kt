package com.naryzach.journal.ui.timeline

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.DriveFileMove
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SearchOff
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.CloudOff
import androidx.compose.material.icons.outlined.MenuBook
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.core.MOOD_NAMES
import com.naryzach.journal.data.EntryItem
import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.ui.components.AppCard
import com.naryzach.journal.ui.components.ColorDot
import com.naryzach.journal.ui.components.EmptyState
import com.naryzach.journal.ui.components.EntryCard
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.MoodIcon
import com.naryzach.journal.ui.components.TagChip
import com.naryzach.journal.ui.components.appViewModel
import com.naryzach.journal.ui.components.container
import kotlinx.coroutines.launch
import java.time.LocalDate

private sealed interface MonthRow {
    data class Header(val label: String, val count: Int) : MonthRow
    data class Entry(val item: EntryItem) : MonthRow
}

private fun groupByMonth(items: List<EntryItem>): List<MonthRow> {
    val out = ArrayList<MonthRow>()
    var currentKey = ""
    val counts = items.groupingBy { it.date.year * 100 + it.date.monthValue }.eachCount()
    for (e in items) {
        val key = e.date.year * 100 + e.date.monthValue
        if (key.toString() != currentKey) {
            currentKey = key.toString()
            out.add(MonthRow.Header(Fmt.monthYear(e.date), counts[key] ?: 0))
        }
        out.add(MonthRow.Entry(e))
    }
    return out
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
fun TimelineScreen(
    onOpenEntry: (String) -> Unit,
    onNewEntry: (String?) -> Unit,
    onNewEntryWithPrompt: (String, String?) -> Unit,
    onOpenBackup: () -> Unit,
) {
    val vm = appViewModel { TimelineViewModel(it) }
    val c = container()
    val items by vm.items.collectAsStateWithLifecycle()
    val journals by vm.journals.collectAsStateWithLifecycle()
    val journalId by vm.journalId.collectAsStateWithLifecycle()
    val filter by vm.sheetFilter.collectAsStateWithLifecycle()
    val selected by vm.selected.collectAsStateWithLifecycle()
    val onThisDay by vm.onThisDay.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val entryCount by vm.entryCount.collectAsStateWithLifecycle()
    val backupOn by vm.backupConfigured.collectAsStateWithLifecycle()
    val tagCounts by vm.tagCounts.collectAsStateWithLifecycle()

    val journalById = remember(journals) { journals.associateBy { it.id } }
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    var showFilters by remember { mutableStateOf(false) }
    var showMove by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    val selecting = selected.isNotEmpty()
    val listState = rememberLazyListState()
    val searchFocus = remember { FocusRequester() }
    val hasQueryOrFilter = vm.query.isNotBlank() || filter.isFiltering

    BackHandler(enabled = selecting) { vm.clearSelection() }
    BackHandler(enabled = vm.searching && !selecting) { vm.closeSearch() }
    LaunchedEffect(vm.searching) { if (vm.searching) runCatching { searchFocus.requestFocus() } }

    Scaffold(
        topBar = {
            when {
                selecting -> TopAppBar(
                    title = { Text("${selected.size} selected") },
                    navigationIcon = { IconButton({ vm.clearSelection() }) { Icon(Icons.Filled.Close, "Clear selection") } },
                    actions = {
                        if (journals.size > 1) IconButton({ showMove = true }) { Icon(Icons.AutoMirrored.Filled.DriveFileMove, "Move to another journal") }
                        IconButton({ confirmDelete = true }) { Icon(Icons.Filled.Delete, "Delete") }
                    },
                )
                vm.searching -> TopAppBar(
                    title = {
                        OutlinedTextField(
                            vm.query, vm::updateQuery, placeholder = { Text("Search your entries") }, singleLine = true,
                            modifier = Modifier.fillMaxWidth().focusRequester(searchFocus),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = {}),
                            trailingIcon = { if (vm.query.isNotEmpty()) IconButton({ vm.updateQuery("") }) { Icon(Icons.Filled.Close, "Clear") } },
                        )
                    },
                    navigationIcon = { IconButton({ vm.closeSearch() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Close search") } },
                    actions = { FilterAction(filter.activeCount) { showFilters = true } },
                )
                else -> TopAppBar(
                    title = { Text("Journal", fontWeight = FontWeight.SemiBold) },
                    actions = {
                        IconButton({ vm.searching = true }) { Icon(Icons.Filled.Search, "Search") }
                        FilterAction(filter.activeCount) { showFilters = true }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
                )
            }
        },
        floatingActionButton = {
            if (!selecting) ExtendedFloatingActionButton(onClick = { onNewEntry(journalId) }, icon = { Icon(Icons.Filled.Edit, null) }, text = { Text("Write") })
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize()) {
            if (journals.size > 1) {
                LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    item {
                        FilterChip(journalId == null, { vm.journalId.value = null }, label = { Text("All") })
                    }
                    items(journals, key = { it.id }) { j ->
                        FilterChip(
                            journalId == j.id, { vm.journalId.value = if (journalId == j.id) null else j.id },
                            label = { Text(j.name) }, leadingIcon = { ColorDot(Color(j.color)) },
                        )
                    }
                }
            }
            if (hasQueryOrFilter) ActiveFilters(vm.query, filter, onClear = vm::clearFilters, onRemoveTag = { t -> vm.setFilter(filter.copy(tags = filter.tags - t)) })

            val list = items
            when {
                list == null -> Box(Modifier.fillMaxSize())
                list.isEmpty() && hasQueryOrFilter -> EmptyState(
                    Icons.Filled.SearchOff, "Nothing found", "No entries match. Try fewer words or clear the filters.",
                    action = { TextButton({ vm.updateQuery(""); vm.clearFilters() }) { Text("Clear search and filters") } },
                )
                list.isEmpty() -> EmptyState(
                    Icons.Outlined.MenuBook, if (journalId == null) "Your journal is empty" else "Nothing in this journal yet",
                    "Write a line, a page, or just how the day felt. It stays on this phone unless you set up a backup.",
                    action = { Button({ onNewEntry(journalId) }) { Text("Write your first entry") } },
                )
                else -> {
                    val rows = remember(list) { groupByMonth(list) }
                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        if (!hasQueryOrFilter && !selecting) {
                            if (!backupOn && entryCount >= 3 && !settings.backupNudgeDismissed) item(key = "nudge") {
                                BackupNudge(onSetUp = onOpenBackup, onDismiss = vm::dismissBackupNudge)
                            }
                            if (settings.showPrompts) item(key = "prompt") {
                                PromptCard(vm.prompt, onWrite = { onNewEntryWithPrompt(vm.prompt, journalId) }, onAnother = vm::anotherPrompt)
                            }
                            if (onThisDay.isNotEmpty()) item(key = "onthisday") {
                                OnThisDay(onThisDay, onOpenEntry)
                            }
                        }
                        for (row in rows) when (row) {
                            is MonthRow.Header -> stickyHeader(key = "h-${row.label}") {
                                Row(
                                    Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background).padding(top = 10.dp, bottom = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(row.label, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary, modifier = Modifier.weight(1f))
                                    Text(Fmt.count(row.count, "entry").replace("entrys", "entries"), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            is MonthRow.Entry -> item(key = row.item.id) {
                                val e = row.item
                                EntryCard(
                                    e, e.firstPhoto?.let { c.media.file(it) },
                                    journalColor = if (journalId == null && journals.size > 1) journalById[e.journalId]?.let { Color(it.color) } else null,
                                    selected = e.id in selected,
                                    onClick = { if (selecting) vm.toggleSelect(e.id) else onOpenEntry(e.id) },
                                    onLongClick = { vm.toggleSelect(e.id) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    if (showFilters) FilterSheet(filter, tagCounts.map { it.tag }, onChange = vm::setFilter, onDismiss = { showFilters = false })
    if (showMove) MoveDialog(journals, onPick = { vm.moveSelected(it); showMove = false }, onDismiss = { showMove = false })
    if (confirmDelete) AlertDialog(
        onDismissRequest = { confirmDelete = false },
        title = { Text("Delete ${Fmt.count(selected.size, "entry").replace("entrys", "entries")}?") },
        text = { Text("They go to the trash and are removed for good after 30 days.") },
        confirmButton = {
            TextButton({
                confirmDelete = false
                vm.trashSelected { ids ->
                    scope.launch {
                        val r = snackbar.showSnackbar("Moved ${ids.size} to the trash", actionLabel = "Undo", duration = androidx.compose.material3.SnackbarDuration.Long)
                        if (r == SnackbarResult.ActionPerformed) vm.undoTrash(ids)
                    }
                }
            }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
        },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Cancel") } },
    )
}

@Composable
private fun FilterAction(count: Int, onClick: () -> Unit) {
    IconButton(onClick) {
        BadgedBox(badge = { if (count > 0) Badge { Text("$count") } }) { Icon(Icons.Filled.FilterList, "Filters") }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ActiveFilters(query: String, filter: EntryFilter, onClear: () -> Unit, onRemoveTag: (String) -> Unit) {
    val bits = ArrayList<String>()
    if (query.isNotBlank()) bits.add("“${query.trim()}”")
    if (filter.moods.isNotEmpty()) bits.add(filter.moods.sorted().joinToString("/") { MOOD_NAMES[it] })
    if (filter.starredOnly) bits.add("Favorites")
    if (filter.withPhotos) bits.add("With photos")
    if (filter.fromDay != null || filter.toDay != null) bits.add(
        listOfNotNull(filter.fromDay?.let { LocalDate.ofEpochDay(it).toString() }, filter.toDay?.let { LocalDate.ofEpochDay(it).toString() }).joinToString(" – ")
    )
    FlowRow(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        bits.forEach { Text(it, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary) }
        filter.tags.forEach { t -> TagChip(t, selected = true, onClick = { onRemoveTag(t) }) }
        if (filter.isFiltering) Text("Clear filters", Modifier.clickable { onClear() }, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun PromptCard(prompt: String, onWrite: () -> Unit, onAnother: () -> Unit) {
    AppCard(Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.primaryContainer) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.Lightbulb, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer)
                Text("Something to write about", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.weight(1f))
                IconButton(onAnother, Modifier.size(28.dp)) { Icon(Icons.Filled.Refresh, "Another prompt", Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer) }
            }
            Text(prompt, style = MaterialTheme.typography.bodyLarge.copy(fontFamily = androidx.compose.ui.text.font.FontFamily.Serif), color = MaterialTheme.colorScheme.onPrimaryContainer)
            TextButton(onWrite, contentPadding = PaddingValues(0.dp)) { Text("Write about this") }
        }
    }
}

@Composable
private fun BackupNudge(onSetUp: () -> Unit, onDismiss: () -> Unit) {
    AppCard(Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.tertiaryContainer) {
        Row(Modifier.padding(start = 16.dp, top = 12.dp, bottom = 4.dp, end = 4.dp), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Filled.CloudOff, null, Modifier.padding(top = 2.dp), tint = MaterialTheme.colorScheme.onTertiaryContainer)
            Column(Modifier.weight(1f)) {
                Text("Your journal only lives on this phone", fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onTertiaryContainer)
                Text("Lose the phone, lose the journal. Back it up to a NAS or the cloud in a minute.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onTertiaryContainer)
                Row { TextButton(onSetUp) { Text("Set up backup") }; TextButton(onDismiss) { Text("Not now") } }
            }
        }
    }
}

@Composable
private fun OnThisDay(items: List<EntryItem>, onOpen: (String) -> Unit) {
    AppCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.History, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                Text("On this day", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            }
            for (e in items.take(4)) {
                Row(Modifier.fillMaxWidth().clickable { onOpen(e.id) }.padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("${e.date.year}", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 1.dp))
                    Text(
                        (e.title.ifBlank { e.preview }).ifBlank { "Photo" }, maxLines = 2, overflow = TextOverflow.Ellipsis,
                        style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f),
                    )
                    MoodIcon(e.mood, size = 16.dp)
                }
            }
            if (items.size > 4) Text("+${items.size - 4} more", Modifier.padding(horizontal = 16.dp), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun MoveDialog(journals: List<JournalEntity>, onPick: (String) -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text("Move to journal") },
        text = {
            Column {
                journals.forEach { j ->
                    Row(Modifier.fillMaxWidth().clickable { onPick(j.id) }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        ColorDot(Color(j.color), size = 12.dp); Text(j.name)
                    }
                }
            }
        },
        confirmButton = {}, dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun FilterSheet(filter: EntryFilter, allTags: List<String>, onChange: (EntryFilter) -> Unit, onDismiss: () -> Unit) {
    var datePicker by remember { mutableStateOf<String?>(null) }
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Filter", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
                if (filter.activeCount > 0) TextButton({ onChange(EntryFilter()) }) { Text("Clear all") }
            }
            Text("Mood", style = MaterialTheme.typography.labelLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (m in 1..5) FilterChip(
                    m in filter.moods, { onChange(filter.copy(moods = if (m in filter.moods) filter.moods - m else filter.moods + m)) },
                    label = { MoodIcon(m, size = 22.dp) },
                )
            }
            Text("Show", style = MaterialTheme.typography.labelLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(filter.starredOnly, { onChange(filter.copy(starredOnly = !filter.starredOnly)) }, label = { Text("Favorites") })
                FilterChip(filter.withPhotos, { onChange(filter.copy(withPhotos = !filter.withPhotos)) }, label = { Text("With photos") })
            }
            Text("Dates", style = MaterialTheme.typography.labelLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(filter.fromDay != null, { datePicker = "from" }, label = { Text(filter.fromDay?.let { "From ${LocalDate.ofEpochDay(it)}" } ?: "From") })
                FilterChip(filter.toDay != null, { datePicker = "to" }, label = { Text(filter.toDay?.let { "To ${LocalDate.ofEpochDay(it)}" } ?: "To") })
                if (filter.fromDay != null || filter.toDay != null) TextButton({ onChange(filter.copy(fromDay = null, toDay = null)) }) { Text("Any date") }
            }
            if (allTags.isNotEmpty()) {
                Text("Tags (entries with all of them)", style = MaterialTheme.typography.labelLarge)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    allTags.take(40).forEach { t ->
                        TagChip(t, selected = t in filter.tags, onClick = { onChange(filter.copy(tags = if (t in filter.tags) filter.tags - t else filter.tags + t)) })
                    }
                }
            }
            Button(onDismiss, Modifier.fillMaxWidth().padding(top = 8.dp)) { Text("Done") }
        }
    }
    datePicker?.let { which ->
        com.naryzach.journal.ui.components.DatePickerSheet(
            initialDay = (if (which == "from") filter.fromDay else filter.toDay) ?: LocalDate.now().toEpochDay(),
            onPick = { day -> onChange(if (which == "from") filter.copy(fromDay = day) else filter.copy(toDay = day)); datePicker = null },
            onDismiss = { datePicker = null },
        )
    }
}
