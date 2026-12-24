package com.naryzach.journal.ui.more

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.data.backup.BackupException
import com.naryzach.journal.data.backup.BackupManager
import com.naryzach.journal.data.backup.BackupRun
import com.naryzach.journal.data.backup.BackupTarget
import com.naryzach.journal.data.backup.PinnedTls
import com.naryzach.journal.data.backup.RemoteBackup
import com.naryzach.journal.data.backup.TargetOutcome
import com.naryzach.journal.data.io.ImportException
import com.naryzach.journal.data.io.ImportMode
import com.naryzach.journal.data.io.PassphraseRequired
import com.naryzach.journal.data.settings.AutoBackup
import com.naryzach.journal.data.settings.BackupSettings
import com.naryzach.journal.data.settings.SecretStore
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class Notice(val text: String, val isError: Boolean)

/** A restore that stopped because the backup's passphrase is needed. */
data class PendingRestore(val target: BackupTarget, val backup: RemoteBackup, val mode: ImportMode, val wrong: Boolean)

class BackupViewModel(private val c: AppContainer) : ViewModel() {
    val settings: StateFlow<BackupSettings> = c.settings.backup.stateIn(viewModelScope, SharingStarted.Eagerly, BackupSettings())

    // NAS form
    var url by mutableStateOf("")
    var user by mutableStateOf("")
    var password by mutableStateOf("")
    var folder by mutableStateOf("Journal")

    var busy by mutableStateOf<String?>(null)
    /** Android closes the connections when the screen goes off. A backup is prepared for that, the rest is not. */
    val needsScreen get() = busy != null && busy != BACKING_UP
    var notice by mutableStateOf<Notice?>(null)
    /** Fingerprint of a self-signed certificate waiting for the person's yes / no. */
    var certPrompt by mutableStateOf<String?>(null)

    var hasPassphrase by mutableStateOf(c.secrets.has(SecretStore.BACKUP_PASSPHRASE))
        private set

    var restoreSource by mutableStateOf<BackupTarget?>(null)
    var remote by mutableStateOf<List<RemoteBackup>?>(null)
    var restoreTarget by mutableStateOf<RemoteBackup?>(null)
    var passphrasePrompt by mutableStateOf<PendingRestore?>(null)

    init {
        viewModelScope.launch {
            val s = c.settings.currentBackup()
            url = s.webDav.url; user = s.webDav.user; folder = s.webDav.folder
            password = c.secrets.get(SecretStore.WEBDAV_PASSWORD).orEmpty()
        }
        // one started before this page was opened goes on without it
        viewModelScope.launch { if (c.backups.isRunningByHand()) follow { c.backups.awaitByHand() } }
    }

    private suspend fun update(transform: (BackupSettings) -> BackupSettings) {
        c.settings.updateBackup(transform)
        c.backups.applySchedule(c.settings.currentBackup())
    }

    // ---- cloud / folder ----------------------------------------------------------------------------------

    fun useFolder(uri: Uri, label: String) = viewModelScope.launch {
        busy = "Checking the folder…"
        update { it.copy(folder = it.folder.copy(enabled = true, uri = uri.toString(), label = label)) }
        notice = try {
            Notice(c.backups.destinationFor(BackupTarget.FOLDER, c.settings.currentBackup())!!.test(), false)
        } catch (e: BackupException) {
            Notice(e.message ?: "That folder can't be used.", true)
        }
        busy = null
    }

    fun setFolderEnabled(on: Boolean) = viewModelScope.launch { update { it.copy(folder = it.folder.copy(enabled = on)) } }

    fun forgetFolder() = viewModelScope.launch { update { it.copy(folder = it.folder.copy(enabled = false, uri = "", label = "")) } }

    // ---- NAS ---------------------------------------------------------------------------------------------

    /** Saves the NAS details, tests them, and only switches NAS backups on if the test passes. */
    fun saveWebDav() = viewModelScope.launch {
        busy = "Connecting to your NAS…"
        c.secrets.put(SecretStore.WEBDAV_PASSWORD, password)
        c.settings.updateBackup { it.copy(webDav = it.webDav.copy(url = url.trim(), user = user.trim(), folder = folder.trim().ifBlank { "Journal" })) }
        val cfg = c.settings.currentBackup()
        try {
            val detail = c.backups.destinationFor(BackupTarget.WEBDAV, cfg, password)!!.test()
            update { it.copy(webDav = it.webDav.copy(enabled = true)) }
            notice = Notice(detail, false)
        } catch (e: BackupException) {
            notice = Notice(e.message ?: "Couldn't connect.", true)
            if (e.kind == BackupException.Kind.CERTIFICATE) {
                runCatching { PinnedTls.fetchFingerprint(url.trim().let { u -> if (u.contains("://")) u else "https://$u" }) }.onSuccess { certPrompt = it }
            }
        }
        busy = null
    }

    fun setWebDavEnabled(on: Boolean) = viewModelScope.launch { update { it.copy(webDav = it.webDav.copy(enabled = on)) } }

    fun trustCertificate() = viewModelScope.launch {
        val fp = certPrompt ?: return@launch
        certPrompt = null
        c.settings.updateBackup { it.copy(webDav = it.webDav.copy(trustedCertSha256 = fp)) }
        saveWebDav()
    }

    fun forgetCertificate() = viewModelScope.launch { update { it.copy(webDav = it.webDav.copy(trustedCertSha256 = "")) } }

    fun forgetNas() = viewModelScope.launch {
        c.secrets.remove(SecretStore.WEBDAV_PASSWORD)
        url = ""; user = ""; password = ""; folder = "Journal"
        update { it.copy(webDav = com.naryzach.journal.data.settings.WebDavTarget()) }
    }

    // ---- running -----------------------------------------------------------------------------------------

    fun backupNow(only: BackupTarget? = null) = viewModelScope.launch { follow { c.backups.backUpNow(only) } }

    private suspend fun follow(backup: suspend () -> BackupRun?) {
        busy = BACKING_UP; notice = null
        val run = backup()
        busy = null
        if (run == null) return // the card of each destination says how it went
        if (run.notConfigured) { notice = Notice("Set up a destination and switch it on first.", true); return }
        val failures = run.results.filter { it.value is TargetOutcome.Failure }
        val good = run.results.filter { it.value is TargetOutcome.Success }
        notice = when {
            failures.isNotEmpty() -> Notice(
                failures.entries.joinToString("\n") { (t, r) -> "${t.label}: ${(r as TargetOutcome.Failure).message}" } +
                    if (good.isNotEmpty()) "\nSaved to ${good.keys.joinToString(" and ") { it.label }}." else "",
                true,
            )
            good.isNotEmpty() -> {
                val first = good.values.first() as TargetOutcome.Success
                Notice("Saved to ${good.keys.joinToString(" and ") { it.label }}: ${if (first.entries == 1) "1 entry" else "${first.entries} entries"}, ${first.media} photos and voice notes, ${BackupManager.formatSize(first.sizeBytes)}${if (first.encrypted) ", encrypted" else ""}.", false)
            }
            else -> Notice("Nothing has changed since the last backup.", false)
        }
    }

    // ---- options -----------------------------------------------------------------------------------------

    fun setAuto(auto: AutoBackup) = viewModelScope.launch { update { it.copy(auto = auto) } }
    fun setWifiOnly(on: Boolean) = viewModelScope.launch { update { it.copy(wifiOnly = on) } }
    fun setKeepLast(n: Int) = viewModelScope.launch { update { it.copy(keepLast = n.coerceIn(1, 100)) } }
    fun setIncludeMedia(on: Boolean) = viewModelScope.launch { update { it.copy(includeMedia = on) } }

    fun enableEncryption(passphrase: String) = viewModelScope.launch {
        c.secrets.put(SecretStore.BACKUP_PASSPHRASE, passphrase)
        hasPassphrase = true
        update { it.copy(encrypt = true) }
        notice = Notice("New backups will be encrypted. Keep the passphrase somewhere safe: without it they can't be opened.", false)
    }

    fun disableEncryption() = viewModelScope.launch {
        update { it.copy(encrypt = false) }
        notice = Notice("New backups won't be encrypted. Existing encrypted backups still need the passphrase.", false)
    }

    // ---- restore -----------------------------------------------------------------------------------------

    fun loadRemote(target: BackupTarget) = viewModelScope.launch {
        busy = "Looking for backups…"
        restoreSource = target
        try {
            val list = c.backups.listRemote(target)
            remote = list
            if (list.isEmpty()) notice = Notice("No Journal backups were found at that destination yet.", true)
        } catch (e: BackupException) {
            notice = Notice(e.message ?: "Couldn't list backups.", true)
        }
        busy = null
    }

    fun restore(target: BackupTarget, backup: RemoteBackup, mode: ImportMode, passphrase: String? = null) = viewModelScope.launch {
        busy = "Restoring ${com.naryzach.journal.data.backup.BackupNames.label(backup.name)}… Keep the app open until it is done."
        remote = null; restoreTarget = null; passphrasePrompt = null
        notice = try {
            val report = c.backups.restore(target, backup, mode, passphrase)
            Notice("Restored. ${report.summary}" + report.warnings.joinToString("") { "\n$it" }, false)
        } catch (e: PassphraseRequired) {
            passphrasePrompt = PendingRestore(target, backup, mode, e.wrong)
            null
        } catch (e: BackupException) {
            Notice(e.message ?: "Restore failed.", true)
        } catch (e: ImportException) {
            Notice(e.message ?: "That backup couldn't be read.", true)
        } catch (e: Exception) {
            Notice("Restore failed: ${e.message ?: e.javaClass.simpleName}", true)
        }
        busy = null
    }

    private companion object {
        const val BACKING_UP = "Backing up… You can leave the app, it goes on."
    }
}
