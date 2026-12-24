package com.naryzach.journal.ui.more

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CloudDone
import androidx.compose.material.icons.filled.CloudOff
import androidx.compose.material.icons.filled.Dns
import androidx.compose.material.icons.filled.Error
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Restore
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.data.backup.BackupNames
import com.naryzach.journal.data.backup.BackupSettingsSummary
import com.naryzach.journal.data.backup.BackupTarget
import com.naryzach.journal.data.io.ImportMode
import com.naryzach.journal.data.settings.AutoBackup
import com.naryzach.journal.ui.components.AppCard
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.OptionRow
import com.naryzach.journal.ui.components.SectionTitle
import com.naryzach.journal.ui.components.SwitchRow
import com.naryzach.journal.ui.components.appViewModel
import com.naryzach.journal.ui.components.container

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackupScreen(onBack: () -> Unit) {
    val vm = appViewModel { BackupViewModel(it) }
    val c = container()
    val s by vm.settings.collectAsStateWithLifecycle()
    val context = LocalContext.current
    var editing by remember { mutableStateOf<BackupTarget?>(null) }
    var autoMenu by remember { mutableStateOf(false) }
    var passDialog by remember { mutableStateOf(false) }
    var restoreMenu by remember { mutableStateOf(false) }
    val scroll = rememberScrollState()
    // a result or error is shown at the top, so bring it into view if the person has scrolled down
    LaunchedEffect(vm.notice) { if (vm.notice != null) scroll.animateScrollTo(0) }
    val view = LocalView.current
    DisposableEffect(vm.needsScreen) {
        view.keepScreenOn = vm.needsScreen
        onDispose { view.keepScreenOn = false }
    }

    val treePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri: Uri? ->
        if (uri != null) {
            runCatching { context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) }
            vm.useFolder(uri, DocumentFile.fromTreeUri(context, uri)?.name ?: "Selected folder")
        }
    }

    Scaffold(topBar = { TopAppBar(title = { Text("Backup") }, navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } }) }) { padding ->
        Column(Modifier.padding(padding).imePadding().verticalScroll(scroll).padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            vm.busy?.let { Text(it, style = MaterialTheme.typography.labelLarge); LinearProgressIndicator(Modifier.fillMaxWidth()) }
            vm.notice?.let { n ->
                AppCard(
                    color = if (n.isError) MaterialTheme.colorScheme.errorContainer else MaterialTheme.colorScheme.secondaryContainer,
                    modifier = Modifier.fillMaxWidth().clickable { vm.notice = null },
                ) {
                    Text(n.text, Modifier.padding(14.dp), color = if (n.isError) MaterialTheme.colorScheme.onErrorContainer else MaterialTheme.colorScheme.onSecondaryContainer)
                }
            }

            // ---- status ---------------------------------------------------------------------------
            AppCard(shape = RoundedCornerShape(20.dp)) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Icon(if (s.anyActive) Icons.Filled.CloudDone else Icons.Filled.CloudOff, null, tint = if (s.anyActive) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline)
                        Column(Modifier.weight(1f)) {
                            Text(if (s.anyActive) "Backups are on" else "Backups are off", fontWeight = FontWeight.SemiBold)
                            Text(
                                if (s.anyActive) BackupSettingsSummary.describe(s) else "Switch on a NAS, a cloud folder, or both below.",
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    Button({ vm.backupNow() }, enabled = s.anyActive && vm.busy == null, modifier = Modifier.fillMaxWidth()) { Text("Back up now") }
                }
            }

            // ---- destinations ---------------------------------------------------------------------
            SectionTitle("Where to back up", Modifier.padding(top = 4.dp))
            Text(
                "Use both for the safest setup: a copy at home on the NAS and a copy off-site in the cloud.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            DestinationCard(
                icon = Icons.Filled.Dns, title = "NAS (WebDAV)", configured = s.webDav.isConfigured, enabled = s.webDav.enabled, busy = vm.busy != null,
                body = if (s.webDav.isConfigured) "${s.webDav.url.removePrefix("https://").removePrefix("http://").trimEnd('/')} / ${s.webDav.folder}"
                else "Synology, QNAP, TrueNAS, Unraid, OpenMediaVault, Nextcloud, ownCloud: anything that speaks WebDAV.",
                lastAt = s.webDav.lastAt, lastOk = s.webDav.lastOk, lastMessage = s.webDav.lastMessage,
                expanded = editing == BackupTarget.WEBDAV,
                onToggleExpanded = { editing = if (editing == BackupTarget.WEBDAV) null else BackupTarget.WEBDAV },
                onEnabled = { vm.setWebDavEnabled(it) },
                onBackupNow = { vm.backupNow(BackupTarget.WEBDAV) },
            ) {
                OutlinedTextField(
                    vm.url, { vm.url = it }, label = { Text("Server address") }, placeholder = { Text("https://nas.local:5006") },
                    singleLine = true, modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
                )
                OutlinedTextField(
                    vm.user, { vm.user = it }, label = { Text("Username") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii),
                )
                OutlinedTextField(
                    vm.password, { vm.password = it }, label = { Text("Password") }, singleLine = true, visualTransformation = PasswordVisualTransformation(),
                    modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = KeyboardType.Password),
                )
                OutlinedTextField(
                    vm.folder, { vm.folder = it }, label = { Text("Folder on the NAS") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    supportingText = { Text("Created for you if it doesn't exist.") },
                )
                if (vm.url.trim().startsWith("http://", ignoreCase = true)) Text(
                    "This address isn't encrypted (http). That's fine at home, but your password and journal travel unprotected. Use https if your NAS supports it, or turn on backup encryption below.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error,
                )
                if (s.webDav.trustedCertSha256.isNotBlank()) Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Trusting a self-signed certificate", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                    TextButton({ vm.forgetCertificate() }) { Text("Forget") }
                }
                Button({ vm.saveWebDav() }, enabled = vm.url.isNotBlank() && vm.busy == null, modifier = Modifier.fillMaxWidth()) { Text("Test connection and save") }
                if (s.webDav.isConfigured) TextButton({ vm.forgetNas() }) { Text("Remove this NAS", color = MaterialTheme.colorScheme.error) }
            }

            DestinationCard(
                icon = Icons.Filled.Folder, title = "Cloud or folder", configured = s.folder.isConfigured, enabled = s.folder.enabled, busy = vm.busy != null,
                body = if (s.folder.isConfigured) s.folder.label.ifBlank { "Selected folder" }
                else "Google Drive, OneDrive, Dropbox, Nextcloud, or any folder on the phone. You pick it with Android's file picker, so Journal never sees your cloud password.",
                lastAt = s.folder.lastAt, lastOk = s.folder.lastOk, lastMessage = s.folder.lastMessage,
                expanded = editing == BackupTarget.FOLDER,
                onToggleExpanded = { editing = if (editing == BackupTarget.FOLDER) null else BackupTarget.FOLDER },
                onEnabled = { vm.setFolderEnabled(it) },
                onBackupNow = { vm.backupNow(BackupTarget.FOLDER) },
            ) {
                OutlinedButton({ c.lock.expectExternalScreen(); treePicker.launch(null) }) {
                    Icon(Icons.Filled.Folder, null); Text(if (s.folder.isConfigured) "Choose a different folder" else "Choose a folder", Modifier.padding(start = 8.dp))
                }
                Text(
                    "In the picker, open the menu (≡) to switch between Drive, Downloads and other apps. File managers that mount SMB shares (Solid Explorer, CX File Explorer) show up there too, so a NAS folder works this way as well.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (s.folder.isConfigured) TextButton({ vm.forgetFolder() }) { Text("Stop using this folder", color = MaterialTheme.colorScheme.error) }
            }

            // ---- protect --------------------------------------------------------------------------
            SectionTitle("Protect", Modifier.padding(top = 4.dp))
            SwitchRow(
                "Encrypt backups with a passphrase", s.encrypt,
                if (s.encrypt) "Only someone with your passphrase can read the copies on the NAS or in the cloud." else "Recommended for cloud copies: they are readable by anyone who can open the folder.",
            ) { on -> if (on) passDialog = true else vm.disableEncryption() }
            if (s.encrypt) AppCard(color = MaterialTheme.colorScheme.tertiaryContainer, modifier = Modifier.fillMaxWidth()) {
                Row(Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                    Icon(Icons.Filled.Lock, null, tint = MaterialTheme.colorScheme.onTertiaryContainer)
                    Text(
                        "Journal can't recover a lost passphrase. If you forget it, encrypted backups can never be opened. Write it down somewhere safe.",
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onTertiaryContainer,
                    )
                }
            }
            SwitchRow("Include photos and voice notes", s.includeMedia, if (s.includeMedia) "Backups hold everything. They're larger." else "Backups hold only the writing: small and fast, but photos and voice notes are not protected.") { vm.setIncludeMedia(it) }

            // ---- automatic ------------------------------------------------------------------------
            SectionTitle("Automatic backups", Modifier.padding(top = 4.dp))
            Column {
                Row(Modifier.fillMaxWidth().clickable(enabled = s.anyActive) { autoMenu = true }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("When", Modifier.weight(1f))
                    Text(s.auto.label, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                    DropdownMenu(autoMenu, { autoMenu = false }) {
                        AutoBackup.entries.forEach { a -> DropdownMenuItem(text = { Text(a.label) }, onClick = { vm.setAuto(a); autoMenu = false }) }
                    }
                }
                SwitchRow("Only on Wi-Fi", s.wifiOnly) { vm.setWifiOnly(it) }
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 4.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text("Keep the latest")
                        Text("Older backups are deleted automatically", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    IconButton({ vm.setKeepLast(s.keepLast - 1) }) { Icon(Icons.Filled.Remove, "Keep fewer") }
                    Text("${s.keepLast}", fontWeight = FontWeight.Bold)
                    IconButton({ vm.setKeepLast(s.keepLast + 1) }) { Icon(Icons.Filled.Add, "Keep more") }
                }
            }

            // ---- restore --------------------------------------------------------------------------
            SectionTitle("Restore", Modifier.padding(top = 4.dp))
            OutlinedButton(
                {
                    when {
                        s.webDav.isConfigured && s.folder.isConfigured -> restoreMenu = true
                        s.webDav.isConfigured -> vm.loadRemote(BackupTarget.WEBDAV)
                        s.folder.isConfigured -> vm.loadRemote(BackupTarget.FOLDER)
                    }
                },
                enabled = (s.webDav.isConfigured || s.folder.isConfigured) && vm.busy == null, modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(Icons.Filled.Restore, null); Text("Restore from a backup", Modifier.padding(start = 8.dp))
                DropdownMenu(restoreMenu, { restoreMenu = false }) {
                    DropdownMenuItem(text = { Text("From the NAS") }, onClick = { restoreMenu = false; vm.loadRemote(BackupTarget.WEBDAV) })
                    DropdownMenuItem(text = { Text("From the cloud folder") }, onClick = { restoreMenu = false; vm.loadRemote(BackupTarget.FOLDER) })
                }
            }
            Text(
                "New phone? Set up the same destination here, then restore. Or open a downloaded backup file from Import & export.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    // ---- dialogs ----------------------------------------------------------------------------------
    if (passDialog) PassphraseDialog(
        "Encrypt backups", "Choose a passphrase", confirmLabel = "Turn on", requireConfirmation = true,
        onDone = { vm.enableEncryption(it); passDialog = false }, onDismiss = { passDialog = false },
    )
    vm.certPrompt?.let { fingerprint ->
        AlertDialog(
            onDismissRequest = { vm.certPrompt = null }, title = { Text("Trust this server?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("The NAS's certificate isn't signed by a public authority, which is normal for a home NAS. If this fingerprint matches the one in your NAS's certificate settings, you can trust exactly this certificate.")
                    Text(fingerprint, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace)
                }
            },
            confirmButton = { TextButton({ vm.trustCertificate() }) { Text("Trust this certificate") } },
            dismissButton = { TextButton({ vm.certPrompt = null }) { Text("Don't trust") } },
        )
    }
    val source = vm.restoreSource
    vm.remote?.takeIf { it.isNotEmpty() && vm.restoreTarget == null && source != null }?.let { list ->
        AlertDialog(
            onDismissRequest = { vm.remote = null }, title = { Text("Choose a backup") },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    list.forEach { b ->
                        Column(Modifier.fillMaxWidth().clickable { vm.restoreTarget = b }.padding(vertical = 10.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(BackupNames.label(b.name), fontWeight = FontWeight.SemiBold)
                                if (b.isEncrypted) Icon(Icons.Filled.Lock, "Encrypted", Modifier.size(14.dp), tint = MaterialTheme.colorScheme.primary)
                            }
                            Text(
                                (if (b.modifiedAt > 0) "${Fmt.dateTime(b.modifiedAt)}  ·  " else "") + Fmt.size(b.sizeBytes),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        HorizontalDivider()
                    }
                }
            },
            confirmButton = {}, dismissButton = { TextButton({ vm.remote = null }) { Text("Cancel") } },
        )
    }
    vm.restoreTarget?.let { target ->
        var mode by remember { mutableStateOf(ImportMode.MERGE) }
        AlertDialog(
            onDismissRequest = { vm.restoreTarget = null }, title = { Text("Restore ${BackupNames.label(target.name)}") },
            text = {
                Column {
                    OptionRow(mode == ImportMode.MERGE, "Merge with what's on this phone", "Adds missing entries and takes the newer version of any entry in both") { mode = ImportMode.MERGE }
                    OptionRow(mode == ImportMode.REPLACE, "Replace everything on this phone", "Makes this phone match the backup exactly") { mode = ImportMode.REPLACE }
                    if (mode == ImportMode.REPLACE) Text("Entries written since this backup are deleted.", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(top = 8.dp))
                }
            },
            confirmButton = { TextButton({ vm.restoreSource?.let { vm.restore(it, target, mode) } }) { Text("Restore") } },
            dismissButton = { TextButton({ vm.restoreTarget = null }) { Text("Cancel") } },
        )
    }
    vm.passphrasePrompt?.let { p ->
        PassphraseDialog(
            "This backup is encrypted", "Passphrase", confirmLabel = "Restore", requireConfirmation = false,
            onDone = { vm.restore(p.target, p.backup, p.mode, it) }, onDismiss = { vm.passphrasePrompt = null },
            error = if (p.wrong) "That passphrase didn't open it. Try again." else null,
        )
    }
}

@Composable
private fun DestinationCard(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    title: String,
    configured: Boolean,
    enabled: Boolean,
    busy: Boolean,
    body: String,
    lastAt: Long,
    lastOk: Boolean,
    lastMessage: String,
    expanded: Boolean,
    onToggleExpanded: () -> Unit,
    onEnabled: (Boolean) -> Unit,
    onBackupNow: () -> Unit,
    form: @Composable () -> Unit,
) {
    OutlinedCard(
        shape = RoundedCornerShape(16.dp),
        border = BorderStroke(if (enabled) 2.dp else 1.dp, if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(Modifier.clickable(onClick = onToggleExpanded), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
                Column(Modifier.weight(1f)) {
                    Text(title, fontWeight = FontWeight.SemiBold)
                    Text(body, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(enabled, onEnabled, enabled = configured)
            }
            if (configured && lastAt > 0) Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Icon(if (lastOk) Icons.Filled.CheckCircle else Icons.Filled.Error, null, Modifier.size(16.dp).padding(top = 2.dp), tint = if (lastOk) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
                Text(
                    "${BackupSettingsSummary.whenText(lastAt)}\n$lastMessage", style = MaterialTheme.typography.bodySmall,
                    color = if (lastOk) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.error,
                )
            }
            if (configured && enabled) TextButton(onBackupNow, enabled = !busy) { Text("Back up to this destination now") }
            TextButton(onToggleExpanded) { Text(if (expanded) "Hide settings" else if (configured) "Change settings" else "Set up") }
            if (expanded) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { form() }
        }
    }
}

@Composable
internal fun PassphraseDialog(title: String, label: String, confirmLabel: String, requireConfirmation: Boolean, onDone: (String) -> Unit, onDismiss: () -> Unit, error: String? = null) {
    var a by remember { mutableStateOf("") }
    var b by remember { mutableStateOf("") }
    var show by remember { mutableStateOf(false) }
    val tooShort = requireConfirmation && a.isNotEmpty() && a.length < 8
    val mismatch = requireConfirmation && b.isNotEmpty() && a != b
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    a, { a = it }, label = { Text(label) }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    visualTransformation = if (show) androidx.compose.ui.text.input.VisualTransformation.None else PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password), isError = tooShort || error != null,
                    supportingText = when {
                        error != null -> ({ Text(error) })
                        requireConfirmation -> ({ Text("At least 8 characters. A few random words is best.") })
                        else -> null
                    },
                )
                if (requireConfirmation) OutlinedTextField(
                    b, { b = it }, label = { Text("Type it again") }, singleLine = true, modifier = Modifier.fillMaxWidth(), isError = mismatch,
                    visualTransformation = if (show) androidx.compose.ui.text.input.VisualTransformation.None else PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                )
                SwitchRow("Show", show) { show = it }
            }
        },
        confirmButton = { TextButton({ onDone(a) }, enabled = if (requireConfirmation) a.length >= 8 && a == b else a.isNotEmpty()) { Text(confirmLabel) } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}
