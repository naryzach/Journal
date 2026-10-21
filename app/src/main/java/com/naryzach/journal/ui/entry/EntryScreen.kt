package com.naryzach.journal.ui.entry

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.DriveFileMove
import androidx.compose.material.icons.automirrored.filled.Notes
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PictureAsPdf
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.RestoreFromTrash
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.core.MOOD_NAMES
import com.naryzach.journal.core.Md
import com.naryzach.journal.core.TextExport
import com.naryzach.journal.data.EntryDraft
import com.naryzach.journal.data.db.AttachmentKind
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.ui.components.AudioRow
import com.naryzach.journal.ui.components.ColorDot
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.MarkdownView
import com.naryzach.journal.ui.components.MoodIcon
import com.naryzach.journal.ui.components.PhotoThumb
import com.naryzach.journal.ui.components.TagChip
import com.naryzach.journal.ui.components.appViewModel
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.components.moodColor
import com.naryzach.journal.ui.theme.writing
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

sealed interface EntryState {
    data object Loading : EntryState
    data object Missing : EntryState
    data class Ready(val draft: EntryDraft) : EntryState
}

class EntryViewModel(private val c: AppContainer, private val id: String) : ViewModel() {
    val state: StateFlow<EntryState> = c.repo.observeDraft(id).map { if (it == null) EntryState.Missing else EntryState.Ready(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, EntryState.Loading)
    val journals: StateFlow<List<JournalEntity>> = c.repo.journals.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    fun toggleStar(current: Boolean) { viewModelScope.launch { c.repo.setStarred(id, !current) } }
    fun toggleTask(body: String, line: Int) { viewModelScope.launch { c.repo.setBody(id, Md.toggleTask(body, line)) } }
    fun trash(onDone: () -> Unit) { viewModelScope.launch { c.repo.trash(listOf(id)); onDone() } }
    fun restore() { viewModelScope.launch { c.repo.restore(listOf(id)) } }
    fun deleteForever(onDone: () -> Unit) { viewModelScope.launch { c.repo.deleteForever(listOf(id)); onDone() } }
    fun move(journalId: String) { viewModelScope.launch { c.repo.move(listOf(id), journalId) } }
    fun duplicate(onDone: (String) -> Unit) { viewModelScope.launch { c.repo.duplicate(id)?.let(onDone) } }

    suspend fun exportEntry() = c.dataManager.loadForExport(listOf(id)).firstOrNull()

    /** Writes the entry as a PDF in the cache and returns it for the share sheet. */
    suspend fun makePdf(context: Context): File? = withContext(Dispatchers.IO) {
        val e = exportEntry() ?: return@withContext null
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
        val file = File(dir, "entry-${e.dateTime.toLocalDate()}.pdf")
        file.outputStream().use { c.pdf.write(it, listOf(e), e.title.ifBlank { "Journal entry" }) }
        file
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun EntryScreen(
    id: String,
    onBack: () -> Unit,
    onEdit: (String) -> Unit,
    onOpenPhoto: (String, Int) -> Unit,
    onOpenTag: (String) -> Unit,
    onOpenPerson: ((String) -> Unit)? = null,
    onOpenEntry: (String) -> Unit,
) {
    val vm = appViewModel(key = "entry-$id") { EntryViewModel(it, id) }
    val c = container()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val state by vm.state.collectAsStateWithLifecycle()
    val journals by vm.journals.collectAsStateWithLifecycle()
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmForever by remember { mutableStateOf(false) }
    var moveDialog by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val w = MaterialTheme.writing

    val draft = (state as? EntryState.Ready)?.draft
    if (state is EntryState.Missing) { onBack(); return }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {},
                navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } },
                actions = {
                    if (draft != null && draft.deletedAt == null) {
                        IconButton({ vm.toggleStar(draft.starred) }) {
                            Icon(if (draft.starred) Icons.Filled.Star else Icons.Filled.StarBorder, if (draft.starred) "Remove from favorites" else "Add to favorites",
                                tint = if (draft.starred) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        IconButton({ onEdit(id) }) { Icon(Icons.Filled.Edit, "Edit") }
                        IconButton({ menu = true }) { Icon(Icons.Filled.MoreVert, "More") }
                        DropdownMenu(menu, { menu = false }) {
                            DropdownMenuItem(text = { Text("Share text") }, leadingIcon = { Icon(Icons.Filled.Share, null) }, onClick = {
                                menu = false
                                scope.launch {
                                    val e = vm.exportEntry() ?: return@launch
                                    c.lock.expectExternalScreen()
                                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                                        .putExtra(Intent.EXTRA_TEXT, TextExport.render(e)).putExtra(Intent.EXTRA_SUBJECT, e.title.ifBlank { "Journal entry" }), null))
                                }
                            })
                            DropdownMenuItem(text = { Text("Share as PDF") }, leadingIcon = { Icon(Icons.Filled.PictureAsPdf, null) }, onClick = {
                                menu = false
                                scope.launch {
                                    busy = true
                                    val f = runCatching { vm.makePdf(context) }.getOrNull()
                                    busy = false
                                    if (f != null) {
                                        val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", f)
                                        c.lock.expectExternalScreen()
                                        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("application/pdf")
                                            .putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null))
                                    }
                                }
                            })
                            if (journals.size > 1) DropdownMenuItem(text = { Text("Move to journal") }, leadingIcon = { Icon(Icons.AutoMirrored.Filled.DriveFileMove, null) }, onClick = { menu = false; moveDialog = true })
                            DropdownMenuItem(text = { Text("Duplicate") }, leadingIcon = { Icon(Icons.Filled.ContentCopy, null) }, onClick = { menu = false; vm.duplicate(onOpenEntry) })
                            DropdownMenuItem(text = { Text("Delete") }, leadingIcon = { Icon(Icons.Filled.Delete, null, tint = MaterialTheme.colorScheme.error) }, onClick = { menu = false; confirmDelete = true })
                        }
                    }
                },
            )
        },
    ) { padding ->
        if (draft == null) return@Scaffold
        val journal = journals.firstOrNull { it.id == draft.journalId }
        val zone = draft.zone()
        val photos = draft.attachments.filter { it.kind == AttachmentKind.PHOTO }
        val audio = draft.attachments.filter { it.kind == AttachmentKind.AUDIO }
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 48.dp)) {
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth().padding(bottom = 8.dp))
            if (draft.deletedAt != null) {
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.errorContainer).padding(start = 14.dp, top = 6.dp, bottom = 6.dp, end = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("This entry is in the trash.", Modifier.weight(1f), color = MaterialTheme.colorScheme.onErrorContainer)
                    TextButton({ vm.restore() }) { Icon(Icons.Filled.RestoreFromTrash, null, Modifier.size(18.dp)); Text("Restore", Modifier.padding(start = 6.dp)) }
                    TextButton({ confirmForever = true }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
                }
            }
            // date line
            Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (journal != null) { ColorDot(Color(journal.color)); Text(journal.name, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            }
            Text(
                Fmt.fullDate(draft.date), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(top = 6.dp),
            )
            Text(Fmt.time(draft.createdAt, zone), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (draft.title.isNotBlank()) Text(
                draft.title, modifier = Modifier.padding(top = 10.dp),
                style = MaterialTheme.typography.headlineMedium.copy(fontFamily = w.family, fontSize = (28 * w.scale).sp, lineHeight = (36 * w.scale).sp), fontWeight = FontWeight.Bold,
            )
            if (draft.placeName.isNotBlank() || draft.weather.isNotBlank() || draft.mood in 1..5) FlowRow(
                Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (draft.mood in 1..5) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    MoodIcon(draft.mood, size = 20.dp); Text(MOOD_NAMES[draft.mood], style = MaterialTheme.typography.labelLarge, color = moodColor(draft.mood))
                }
                if (draft.placeName.isNotBlank()) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(Icons.Filled.Place, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(draft.placeName, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (draft.weather.isNotBlank()) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(Icons.Filled.WbSunny, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(draft.weather, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            if (draft.body.isNotBlank()) MarkdownView(
                draft.body, Modifier.padding(top = 18.dp),
                onToggleTask = if (draft.deletedAt == null) { line -> vm.toggleTask(draft.body, line) } else null,
            )
            if (photos.isNotEmpty()) {
                if (photos.size == 1) PhotoThumb(
                    c.media.file(photos[0].fileName), Modifier.padding(top = 18.dp).fillMaxWidth().height(240.dp).clip(RoundedCornerShape(16.dp)).clickable { onOpenPhoto(id, 0) },
                    px = 1200,
                ) else LazyRow(Modifier.padding(top = 18.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(end = 8.dp)) {
                    itemsIndexed(photos, key = { _, p -> p.id }) { i, p ->
                        PhotoThumb(c.media.file(p.fileName), Modifier.size(150.dp).clip(RoundedCornerShape(14.dp)).clickable { onOpenPhoto(id, i) }, px = 500)
                    }
                }
            }
            if (audio.isNotEmpty()) Column(Modifier.padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                audio.forEach { AudioRow(it.id, c.media.file(it.fileName), it.durationMs) }
            }
            if (draft.people.isNotEmpty()) FlowRow(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                draft.people.forEach { p ->
                    AssistChip(
                        onClick = { onOpenPerson?.invoke(p) },
                        label = { Text(p) },
                        leadingIcon = { Icon(Icons.Outlined.Person, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.primary) },
                    )
                }
            }
            if (draft.tags.isNotEmpty()) FlowRow(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                draft.tags.forEach { t -> TagChip(t, onClick = { onOpenTag(t) }) }
            }
            val words = Md.wordCount(draft.title + "\n" + draft.body)
            Text(
                "${Fmt.count(words, "word")}" + if (draft.updatedAt > 0) "  ·  edited ${Fmt.dateTime(draft.updatedAt, zone)}" else "",
                Modifier.padding(top = 24.dp), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.outline,
            )
        }
    }

    if (confirmDelete) AlertDialog(
        onDismissRequest = { confirmDelete = false }, title = { Text("Move to trash?") },
        text = { Text("You can bring it back from the trash within 30 days.") },
        confirmButton = { TextButton({ confirmDelete = false; vm.trash(onBack) }) { Text("Move to trash", color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Cancel") } },
    )
    if (confirmForever) AlertDialog(
        onDismissRequest = { confirmForever = false }, title = { Text("Delete forever?") },
        text = { Text("This entry, its photos and voice notes will be gone for good.") },
        confirmButton = { TextButton({ confirmForever = false; vm.deleteForever(onBack) }) { Text("Delete forever", color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton({ confirmForever = false }) { Text("Cancel") } },
    )
    if (moveDialog) AlertDialog(
        onDismissRequest = { moveDialog = false }, title = { Text("Move to journal") },
        text = {
            Column {
                journals.forEach { j ->
                    Row(Modifier.fillMaxWidth().clickable { vm.move(j.id); moveDialog = false }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        ColorDot(Color(j.color), size = 12.dp); Text(j.name, fontWeight = if (j.id == draft?.journalId) FontWeight.Bold else FontWeight.Normal)
                    }
                }
            }
        },
        confirmButton = {}, dismissButton = { TextButton({ moveDialog = false }) { Text("Cancel") } },
    )
}
