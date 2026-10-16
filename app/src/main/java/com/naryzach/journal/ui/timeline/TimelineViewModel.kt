package com.naryzach.journal.ui.timeline

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.core.Prompts
import com.naryzach.journal.data.EntryItem
import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.data.db.TagCount
import com.naryzach.journal.data.settings.AppSettings
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.time.LocalDate

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
class TimelineViewModel(private val c: AppContainer) : ViewModel() {
    /** null = every journal. */
    val journalId = MutableStateFlow<String?>(null)

    var query by mutableStateOf("")
        private set
    private val queryFlow = MutableStateFlow("")
    var searching by mutableStateOf(false)

    /** Tag / mood / favourite / photo / date filters from the filter sheet (journal and text are added separately). */
    val sheetFilter = MutableStateFlow(EntryFilter())

    val selected = MutableStateFlow<Set<String>>(emptySet())

    val settings: StateFlow<AppSettings> = c.settings.settings.stateIn(viewModelScope, SharingStarted.Eagerly, AppSettings())
    val journals: StateFlow<List<JournalEntity>> = c.repo.journals.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val tagCounts: StateFlow<List<TagCount>> = c.repo.tagCounts.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val entryCount: StateFlow<Int> = c.repo.entryCount.stateIn(viewModelScope, SharingStarted.Eagerly, 0)
    val backupConfigured: StateFlow<Boolean> = c.settings.backup.map { it.anyActive }.stateIn(viewModelScope, SharingStarted.Eagerly, true)

    /** The entries to show; null while the first read is running. */
    val items: StateFlow<List<EntryItem>?> =
        combine(journalId, queryFlow.debounce(180), sheetFilter) { j, q, f -> f.copy(journalId = j, text = q) }
            .flatMapLatest { c.repo.entries(it) }
            .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val today = LocalDate.now()

    /** Entries written on this calendar day in earlier years. */
    val onThisDay: StateFlow<List<EntryItem>> = journalId.flatMapLatest {
        c.repo.entries(EntryFilter(journalId = it, monthDay = "%02d-%02d".format(today.monthValue, today.dayOfMonth), beforeDay = today.toEpochDay()))
    }.stateIn(viewModelScope, SharingStarted.Lazily, emptyList())

    var prompt by mutableStateOf(Prompts.forDay(today.toEpochDay()))
        private set

    fun anotherPrompt() { prompt = Prompts.random(prompt) }

    fun updateQuery(text: String) { query = text; queryFlow.value = text }

    fun closeSearch() { searching = false; updateQuery("") }

    fun setFilter(f: EntryFilter) { sheetFilter.value = f }

    fun clearFilters() { sheetFilter.value = EntryFilter() }

    fun toggleSelect(id: String) {
        selected.value = selected.value.let { if (id in it) it - id else it + id }
    }

    fun clearSelection() { selected.value = emptySet() }

    fun trashSelected(onDone: (List<String>) -> Unit) {
        val ids = selected.value.toList()
        viewModelScope.launch { c.repo.trash(ids); clearSelection(); onDone(ids) }
    }

    fun undoTrash(ids: List<String>) { viewModelScope.launch { c.repo.restore(ids) } }

    fun moveSelected(journalId: String) {
        val ids = selected.value.toList()
        viewModelScope.launch { c.repo.move(ids, journalId); clearSelection() }
    }

    fun dismissBackupNudge() { viewModelScope.launch { c.settings.update { it.copy(backupNudgeDismissed = true) } } }
}
