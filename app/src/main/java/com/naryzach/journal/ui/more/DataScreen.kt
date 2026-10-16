package com.naryzach.journal.ui.more

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.TextSnippet
import androidx.compose.material.icons.filled.Archive
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.PictureAsPdf
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.core.BackupCrypto
import com.naryzach.journal.data.backup.BackupNames
import com.naryzach.journal.data.db.EntryFilter
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.data.io.ImportException
import com.naryzach.journal.data.io.ImportMode
import com.naryzach.journal.data.io.ImportReport
import com.naryzach.journal.data.io.PassphraseRequired
import com.naryzach.journal.data.settings.SecretStore
import com.naryzach.journal.ui.components.AppCard
import com.naryzach.journal.ui.components.DatePickerSheet
import com.naryzach.journal.ui.components.OptionRow
import com.naryzach.journal.ui.components.SectionTitle
import com.naryzach.journal.ui.components.SwitchRow
import com.naryzach.journal.ui.components.appViewModel
import com.naryzach.journal.ui.components.container
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

enum class ExportKind(val title: String, val mime: String) {
    BACKUP("Backup file", "application/zip"),
    BACKUP_ENCRYPTED("Encrypted backup file", "application/octet-stream"),
    MARKDOWN("Markdown files", "application/zip"),
    PDF("PDF book", "application/pdf"),
    TEXT("Plain text", "text/plain"),
}

private data class PendingImport(val uris: List<Uri>, val mode: ImportMode = ImportMode.MERGE, val passphraseWrong: Boolean? = null)

class DataViewModel(private val c: AppContainer) : ViewModel() {
    val journals: StateFlow<List<JournalEntity>> = c.repo.journals.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    var busy by mutableStateOf<String?>(null)
    var notice by mutableStateOf<Notice?>(null)

    // what the Markdown / PDF / text exports cover
    var scopeJournal by mutableStateOf<String?>(null)
    var fromDay by mutableStateOf<Long?>(null)
    var toDay by mutableStateOf<Long?>(null)
    var scopeCount by mutableStateOf(0)
        private set

    var pendingExport by mutableStateOf<ExportKind?>(null)
    var backupPassphrase: String? = null

    val scope get() = EntryFilter(journalId = scopeJournal, fromDay = fromDay, toDay = toDay)

    suspend fun refreshCount() { scopeCount = c.repo.entriesOnce(scope).size }

    fun export(kind: ExportKind, uri: Uri) {
        viewModelScope.launch {
            busy = "Writing ${kind.title.lowercase()}…"
            notice = try {
                val resolver = c.appContext.contentResolver
                val out = resolver.openOutputStream(uri, "w") ?: throw ImportException("Couldn't open that file for writing.")
                out.use { sink ->
                    when (kind) {
                        ExportKind.BACKUP, ExportKind.BACKUP_ENCRYPTED -> writeBackup(sink, kind == ExportKind.BACKUP_ENCRYPTED)
                        ExportKind.MARKDOWN -> c.dataManager.writeMarkdownZip(sink, c.dataManager.loadForExport(scope))
                        ExportKind.TEXT -> c.dataManager.writeText(sink, c.dataManager.loadForExport(scope))
                        ExportKind.PDF -> {
                            val entries = c.dataManager.loadForExport(scope)
                            withContext(Dispatchers.IO) { c.pdf.write(sink, entries, journalTitle()) }
                        }
                    }
                }
                Notice("Saved. ${kind.title} written with ${scopeText(kind)}.", false)
            } catch (e: Exception) {
                Notice("Couldn't export: ${e.message ?: e.javaClass.simpleName}", true)
            }
            backupPassphrase = null
            busy = null
        }
    }

    private fun scopeText(kind: ExportKind) = when (kind) {
        ExportKind.BACKUP, ExportKind.BACKUP_ENCRYPTED -> "your whole journal"
        else -> "$scopeCount ${if (scopeCount == 1) "entry" else "entries"}"
    }

    private fun journalTitle() = journals.value.firstOrNull { it.id == scopeJournal }?.name ?: "My Journal"

    private suspend fun writeBackup(sink: java.io.OutputStream, encrypted: Boolean) = withContext(Dispatchers.IO) {
        val temp = File.createTempFile("export", ".zip", c.appContext.cacheDir)
        try {
            temp.outputStream().use { c.dataManager.writeBackupZip(it, includeMedia = true) }
            c.dataManager.verifyBackupZip(temp)
            if (encrypted) {
                val pw = backupPassphrase ?: throw ImportException("No passphrase was given.")
                temp.inputStream().buffered().use { i -> BackupCrypto.encrypt(i, sink, pw) }
            } else temp.inputStream().use { it.copyTo(sink) }
        } finally {
            temp.delete()
        }
    }

    // ---- import ------------------------------------------------------------------------------------------

    fun import(uris: List<Uri>, mode: ImportMode, passphrase: String?, onPassphraseNeeded: (wrong: Boolean) -> Unit) {
        viewModelScope.launch {
            busy = "Importing…"
            var total = ImportReport()
            val problems = ArrayList<String>()
            for (u in uris) {
                try {
                    val name = c.appContext.contentResolver.query(u, null, null, null, null)?.use { cur -> if (cur.moveToFirst()) cur.getString(cur.getColumnIndexOrThrow("_display_name")) else null }.orEmpty()
                    total += c.dataManager.importAny({ c.appContext.contentResolver.openInputStream(u) ?: throw ImportException("Couldn't open that file.") }, mode, name, passphrase)
                } catch (e: PassphraseRequired) {
                    busy = null
                    onPassphraseNeeded(e.wrong)
                    return@launch
                } catch (e: ImportException) {
                    problems.add(e.message ?: "A file couldn't be read.")
                } catch (e: Exception) {
                    problems.add("Couldn't import: ${e.message ?: e.javaClass.simpleName}")
                }
            }
            notice = if (problems.isNotEmpty() && total.added + total.updated + total.skipped == 0) Notice(problems.joinToString("\n"), true)
            else Notice(total.summary + (problems + total.warnings).joinToString("") { "\n$it" }, problems.isNotEmpty())
            busy = null
        }
    }

    fun importFolder(uri: Uri) {
        viewModelScope.launch {
            busy = "Reading the folder…"
            notice = try {
                val r = c.dataManager.importFolder(uri)
                Notice(r.summary + r.warnings.joinToString("") { "\n$it" }, false)
            } catch (e: ImportException) {
                Notice(e.message ?: "Nothing could be imported.", true)
            } catch (e: Exception) {
                Notice("Couldn't import: ${e.message ?: e.javaClass.simpleName}", true)
            }
            busy = null
        }
    }

    fun hasStoredPassphrase() = c.secrets.has(SecretStore.BACKUP_PASSPHRASE)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DataScreen(onBack: () -> Unit) {
    val vm = appViewModel { DataViewModel(it) }
    val c = container()
    val context = LocalContext.current
    val journals by vm.journals.collectAsStateWithLifecycle()
    var journalMenu by remember { mutableStateOf(false) }
    var datePicker by remember { mutableStateOf<String?>(null) }
    var backupDialog by remember { mutableStateOf(false) }
    var pending by remember { mutableStateOf<PendingImport?>(null) }
    val scroll = rememberScrollState()
    LaunchedEffect(vm.notice) { if (vm.notice != null) scroll.animateScrollTo(0) }

    LaunchedEffect(vm.scopeJournal, vm.fromDay, vm.toDay) { vm.refreshCount() }
    // the count also changes when entries are added or removed (an import, a delete)
    LaunchedEffect(Unit) { c.repo.entryCount.collect { vm.refreshCount() } }

    fun stamp() = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss"))
    val onSaved: (Uri?) -> Unit = { uri -> val k = vm.pendingExport; if (uri != null && k != null) vm.export(k, uri); vm.pendingExport = null }
    val zipSaver = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip")) { onSaved(it) }
    val binSaver = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { onSaved(it) }
    val pdfSaver = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/pdf")) { onSaved(it) }
    val txtSaver = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { onSaved(it) }
    fun save(kind: ExportKind) {
        vm.pendingExport = kind
        c.lock.expectExternalScreen()
        when (kind) {
            ExportKind.BACKUP -> zipSaver.launch("journal-backup-${stamp()}.zip")
            ExportKind.BACKUP_ENCRYPTED -> binSaver.launch("journal-backup-${stamp()}.zip.enc")
            ExportKind.MARKDOWN -> zipSaver.launch("journal-markdown-${stamp()}.zip")
            ExportKind.PDF -> pdfSaver.launch("journal-${stamp()}.pdf")
            ExportKind.TEXT -> txtSaver.launch("journal-${stamp()}.txt")
        }
    }
    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris -> if (uris.isNotEmpty()) pending = PendingImport(uris) }
    val folderPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            runCatching { context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
            vm.importFolder(uri)
        }
    }

    Scaffold(topBar = { TopAppBar(title = { Text("Import & export") }, navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } }) }) { padding ->
        Column(Modifier.padding(padding).verticalScroll(scroll).padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            vm.busy?.let { Text(it, style = MaterialTheme.typography.labelLarge); LinearProgressIndicator(Modifier.fillMaxWidth()) }
            vm.notice?.let { n ->
                AppCard(
                    color = if (n.isError) MaterialTheme.colorScheme.errorContainer else MaterialTheme.colorScheme.secondaryContainer,
                    modifier = Modifier.fillMaxWidth().clickable { vm.notice = null },
                ) { Text(n.text, Modifier.padding(14.dp), color = if (n.isError) MaterialTheme.colorScheme.onErrorContainer else MaterialTheme.colorScheme.onSecondaryContainer) }
            }

            SectionTitle("Export", Modifier.padding(top = 0.dp))
            Action(Icons.Filled.Archive, "Full backup file", "Everything, as one file: entries, photos, voice notes, templates. Can be encrypted.", enabled = vm.busy == null) { backupDialog = true }

            Text("Books and readable copies", Modifier.padding(top = 12.dp), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            // scope
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                androidx.compose.foundation.layout.Box {
                    FilterChip(vm.scopeJournal != null, { journalMenu = true }, label = { Text(journals.firstOrNull { it.id == vm.scopeJournal }?.name ?: "All journals") })
                    DropdownMenu(journalMenu, { journalMenu = false }) {
                        DropdownMenuItem(text = { Text("All journals") }, onClick = { vm.scopeJournal = null; journalMenu = false })
                        journals.forEach { j -> DropdownMenuItem(text = { Text(j.name) }, onClick = { vm.scopeJournal = j.id; journalMenu = false }) }
                    }
                }
                FilterChip(vm.fromDay != null, { datePicker = "from" }, label = { Text(vm.fromDay?.let { "From ${LocalDate.ofEpochDay(it)}" } ?: "From any date") })
                FilterChip(vm.toDay != null, { datePicker = "to" }, label = { Text(vm.toDay?.let { "To ${LocalDate.ofEpochDay(it)}" } ?: "To today") })
            }
            Text("${vm.scopeCount} ${if (vm.scopeCount == 1) "entry" else "entries"} selected", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Action(Icons.Filled.PictureAsPdf, "PDF book", "Pages you can print or share, with your photos.", enabled = vm.busy == null && vm.scopeCount > 0) { save(ExportKind.PDF) }
            Action(Icons.Filled.Description, "Markdown files", "One .md file per entry plus the photos, in a zip. Works with Obsidian, Logseq and most note apps.", enabled = vm.busy == null && vm.scopeCount > 0) { save(ExportKind.MARKDOWN) }
            Action(Icons.AutoMirrored.Filled.TextSnippet, "Plain text", "All the writing in one .txt file.", enabled = vm.busy == null && vm.scopeCount > 0) { save(ExportKind.TEXT) }

            SectionTitle("Import")
            Action(Icons.Filled.Upload, "From a file", "A Journal backup (.zip or encrypted .enc), a Diarium export (.diary), a Loop Habit Tracker backup (.db), a Day One export (.json or .zip), a zip of Markdown / text notes, or single .md / .txt files.", enabled = vm.busy == null) {
                c.lock.expectExternalScreen(); filePicker.launch(arrayOf("*/*"))
            }
            Action(Icons.Filled.Folder, "From a folder of notes", "Reads every .md and .txt in the folder and below, and the pictures they link to.", enabled = vm.busy == null) {
                c.lock.expectExternalScreen(); folderPicker.launch(null)
            }
            Text(
                "Entries and habits you already have are never duplicated, so it's safe to import the same file twice. Diarium and Day One entries come in with their photos and tags. Loop habits come in with their full check-off history, streaks, and numeric targets.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    datePicker?.let { which ->
        DatePickerSheet(
            initialDay = (if (which == "from") vm.fromDay else vm.toDay) ?: LocalDate.now().toEpochDay(),
            onPick = { d -> if (which == "from") vm.fromDay = d else vm.toDay = d; datePicker = null }, onDismiss = { datePicker = null },
        )
    }
    if (backupDialog) {
        var encrypt by remember { mutableStateOf(false) }
        var pw by remember { mutableStateOf("") }
        var pw2 by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { backupDialog = false }, title = { Text("Save a full backup") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Choose where to save it next: the phone, a cloud drive, or a NAS folder.", style = MaterialTheme.typography.bodyMedium)
                    SwitchRow("Encrypt with a passphrase", encrypt) { encrypt = it }
                    if (encrypt) {
                        androidx.compose.material3.OutlinedTextField(pw, { pw = it }, label = { Text("Passphrase (8+ characters)") }, singleLine = true, visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
                        androidx.compose.material3.OutlinedTextField(pw2, { pw2 = it }, label = { Text("Type it again") }, singleLine = true, visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
                        Text("There's no way to recover a lost passphrase.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                    }
                }
            },
            confirmButton = {
                TextButton({
                    backupDialog = false
                    if (encrypt) { vm.backupPassphrase = pw; save(ExportKind.BACKUP_ENCRYPTED) } else save(ExportKind.BACKUP)
                }, enabled = !encrypt || (pw.length >= 8 && pw == pw2)) { Text("Choose location") }
            },
            dismissButton = { TextButton({ backupDialog = false }) { Text("Cancel") } },
        )
    }
    pending?.let { p ->
        if (p.passphraseWrong == null) {
            var mode by remember { mutableStateOf(ImportMode.MERGE) }
            AlertDialog(
                onDismissRequest = { pending = null }, title = { Text("Import ${p.uris.size} ${if (p.uris.size == 1) "file" else "files"}") },
                text = {
                    Column {
                        Text("If it is a Journal backup:", style = MaterialTheme.typography.labelLarge)
                        OptionRow(mode == ImportMode.MERGE, "Merge with what's here", "Keeps your entries; adds missing ones and newer versions") { mode = ImportMode.MERGE }
                        OptionRow(mode == ImportMode.REPLACE, "Replace everything", "Makes this phone match the backup. Entries written since are deleted.") { mode = ImportMode.REPLACE }
                        Text("Diarium and Day One exports and notes are always added alongside what you have.", Modifier.padding(top = 6.dp), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                },
                confirmButton = {
                    TextButton({
                        val uris = p.uris
                        pending = null
                        vm.import(uris, mode, null) { wrong -> pending = PendingImport(uris, mode, wrong) }
                    }) { Text("Import") }
                },
                dismissButton = { TextButton({ pending = null }) { Text("Cancel") } },
            )
        } else {
            PassphraseDialog(
                "This backup is encrypted", "Passphrase", confirmLabel = "Import", requireConfirmation = false,
                onDone = { pw -> val uris = p.uris; val mode = p.mode; pending = null; vm.import(uris, mode, pw) { wrong -> pending = PendingImport(uris, mode, wrong) } },
                onDismiss = { pending = null },
                error = if (p.passphraseWrong) "That passphrase didn't open it. Try again." else null,
            )
        }
    }
}

@Composable
private fun Action(icon: ImageVector, title: String, body: String, enabled: Boolean = true, onClick: () -> Unit) {
    AppCard(Modifier.fillMaxWidth(), onClick = if (enabled) onClick else null) {
        Row(Modifier.padding(14.dp), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
            Icon(icon, null, Modifier.size(24.dp), tint = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline)
            Column {
                Text(title, fontWeight = FontWeight.SemiBold, color = if (enabled) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.outline)
                Text(body, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}
