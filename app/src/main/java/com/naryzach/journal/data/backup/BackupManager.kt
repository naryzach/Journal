package com.naryzach.journal.data.backup

import android.content.Context
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.await
import androidx.work.workDataOf
import com.naryzach.journal.JournalApp
import com.naryzach.journal.core.BackupCrypto
import com.naryzach.journal.data.JournalRepository
import com.naryzach.journal.data.io.DataManager
import com.naryzach.journal.data.io.ImportMode
import com.naryzach.journal.data.io.ImportReport
import com.naryzach.journal.data.io.PassphraseRequired
import com.naryzach.journal.data.settings.AutoBackup
import com.naryzach.journal.data.settings.BackupSettings
import com.naryzach.journal.data.settings.SecretStore
import com.naryzach.journal.data.settings.SettingsRepository
import com.naryzach.journal.notify.BackupNotification
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.time.LocalDateTime
import java.util.concurrent.TimeUnit

/** The two places a backup can go. Both can be on at once: a copy on the NAS at home and a copy in the cloud. */
enum class BackupTarget(val label: String) {
    FOLDER("Cloud / folder"),
    WEBDAV("NAS"),
}

sealed interface TargetOutcome {
    data class Success(val name: String, val sizeBytes: Long, val pruned: Int, val entries: Int, val media: Int, val encrypted: Boolean = false) : TargetOutcome
    data class Failure(val message: String) : TargetOutcome

    /** A scheduled run found nothing new since this destination's last good backup. */
    data object Unchanged : TargetOutcome
}

data class BackupRun(val results: Map<BackupTarget, TargetOutcome>) {
    val notConfigured get() = results.isEmpty()
    val anyFailure get() = results.values.any { it is TargetOutcome.Failure }
}

class BackupManager(
    context: Context,
    private val repo: JournalRepository,
    private val dataManager: DataManager,
    private val settings: SettingsRepository,
    private val secrets: SecretStore,
) {
    private val appContext = context.applicationContext
    private val mutex = Mutex()
    private val state = appContext.getSharedPreferences("backup_state", Context.MODE_PRIVATE)

    /** Cached copy of the schedule so a write can ask "should a backup be queued?" without reading settings. */
    @Volatile private var autoAfterWriting = false

    fun destinationFor(target: BackupTarget, cfg: BackupSettings, passwordOverride: String? = null): BackupDestination? = when (target) {
        BackupTarget.FOLDER ->
            if (cfg.folder.uri.isBlank()) null else SafBackupDestination(appContext, Uri.parse(cfg.folder.uri), cfg.folder.label)
        BackupTarget.WEBDAV ->
            if (cfg.webDav.url.isBlank()) null
            else WebDavBackupDestination(
                cfg.webDav.url, cfg.webDav.user, passwordOverride ?: secrets.get(SecretStore.WEBDAV_PASSWORD).orEmpty(),
                cfg.webDav.folder, cfg.webDav.trustedCertSha256,
            )
    }

    private fun activeTargets(cfg: BackupSettings): List<BackupTarget> = buildList {
        if (cfg.folder.isActive) add(BackupTarget.FOLDER)
        if (cfg.webDav.isActive) add(BackupTarget.WEBDAV)
    }

    private fun fingerprintKey(t: BackupTarget) = "fp_${t.name}"

    /**
     * Writes a full backup and puts a copy in every destination that is switched on, then trims each one to the newest N.
     * The file is read back and checked before anything is uploaded. Never throws.
     */
    suspend fun runBackup(onlyIfChanged: Boolean = false, only: Set<BackupTarget>? = null): BackupRun = mutex.withLock {
        val cfg = settings.currentBackup()
        val targets = activeTargets(cfg).filter { only == null || it in only }
        if (targets.isEmpty()) return@withLock BackupRun(emptyMap())

        val print = repo.fingerprint() + "|m=${cfg.includeMedia}|e=${cfg.encrypt}"
        val results = LinkedHashMap<BackupTarget, TargetOutcome>()
        val pending = ArrayList<BackupTarget>()
        for (t in targets) {
            val last = when (t) { BackupTarget.FOLDER -> cfg.folder.lastOk to cfg.folder.lastAt; BackupTarget.WEBDAV -> cfg.webDav.lastOk to cfg.webDav.lastAt }
            if (onlyIfChanged && last.first && last.second > 0 && state.getString(fingerprintKey(t), null) == print) results[t] = TargetOutcome.Unchanged
            else pending.add(t)
        }
        if (pending.isEmpty()) return@withLock BackupRun(results)

        val zip = File.createTempFile("journal-backup", ".zip", appContext.cacheDir)
        val sealed = File.createTempFile("journal-backup", ".enc", appContext.cacheDir)
        try {
            val passphrase = if (cfg.encrypt) secrets.get(SecretStore.BACKUP_PASSPHRASE) else null
            if (cfg.encrypt && passphrase.isNullOrEmpty()) {
                pending.forEach { results[it] = TargetOutcome.Failure("Backup encryption is on but its passphrase is missing. Set it again in Backup settings.") }
                return@withLock record(results)
            }
            val summary = try {
                withContext(Dispatchers.IO) { zip.outputStream().use { dataManager.writeBackupZip(it, cfg.includeMedia) } }
                dataManager.verifyBackupZip(zip)
            } catch (e: Exception) {
                val msg = "Couldn't prepare the backup: ${e.message ?: e.javaClass.simpleName}"
                pending.forEach { results[it] = TargetOutcome.Failure(msg) }
                return@withLock record(results)
            }
            val upload: File
            if (passphrase != null) {
                withContext(Dispatchers.IO) { zip.inputStream().buffered().use { i -> sealed.outputStream().buffered().use { o -> BackupCrypto.encrypt(i, o, passphrase) } } }
                upload = sealed
            } else upload = zip

            val name = BackupNames.forTimestamp(LocalDateTime.now(), encrypted = passphrase != null)
            for (t in pending) {
                results[t] = try {
                    val dest = destinationFor(t, cfg) ?: throw BackupException("This destination isn't set up.")
                    dest.upload(name, upload)
                    checkRemoteSize(dest, name, upload.length())
                    val pruned = prune(dest, cfg.keepLast, justWritten = name)
                    state.edit().putString(fingerprintKey(t), print).apply()
                    TargetOutcome.Success(name, upload.length(), pruned, summary.entries, summary.media, encrypted = passphrase != null)
                } catch (e: BackupException) {
                    TargetOutcome.Failure(e.message ?: "Backup failed")
                } catch (e: Exception) {
                    TargetOutcome.Failure("Backup failed: ${e.message ?: e.javaClass.simpleName}")
                }
            }
            record(results)
        } finally {
            zip.delete(); sealed.delete()
        }
    }

    /** After uploading, make sure the destination really holds a file of the size we sent (when it can tell us). */
    private suspend fun checkRemoteSize(dest: BackupDestination, name: String, expected: Long) {
        val remote = runCatching { dest.list() }.getOrNull() ?: return // listing is best-effort
        val found = remote.firstOrNull { it.name == name } ?: throw BackupException("The backup was sent but doesn't show up at the destination.")
        if (found.sizeBytes > 0 && found.sizeBytes != expected) {
            throw BackupException("The copy at the destination is ${found.sizeBytes} bytes but should be $expected. It may be incomplete.")
        }
    }

    private suspend fun prune(dest: BackupDestination, keep: Int, justWritten: String): Int {
        val existing = runCatching { dest.list() }.getOrDefault(emptyList()).sortedByDescending { it.name } // names embed a sortable timestamp
        var removed = 0
        existing.drop(keep.coerceAtLeast(1)).filter { it.name != justWritten }.forEach { runCatching { dest.delete(it); removed++ } }
        runCatching { dest.removeUnfinished() }
        return removed
    }

    private suspend fun record(results: Map<BackupTarget, TargetOutcome>): BackupRun {
        val now = System.currentTimeMillis()
        settings.updateBackup { b ->
            var out = b
            for ((t, r) in results) {
                val (ok, msg) = when (r) {
                    is TargetOutcome.Success -> true to "Saved ${formatSize(r.sizeBytes)}: ${if (r.entries == 1) "1 entry" else "${r.entries} entries"}" + (if (r.media > 0) ", ${r.media} photos and voice notes" else "") + (if (r.encrypted) ", encrypted" else "")
                    is TargetOutcome.Failure -> false to r.message
                    TargetOutcome.Unchanged -> continue
                }
                out = when (t) {
                    BackupTarget.FOLDER -> out.copy(folder = out.folder.copy(lastAt = now, lastOk = ok, lastMessage = msg))
                    BackupTarget.WEBDAV -> out.copy(webDav = out.webDav.copy(lastAt = now, lastOk = ok, lastMessage = msg))
                }
            }
            out
        }
        return BackupRun(results)
    }

    suspend fun listRemote(target: BackupTarget): List<RemoteBackup> {
        val dest = destinationFor(target, settings.currentBackup()) ?: throw BackupException("That destination isn't set up.")
        return dest.list().sortedByDescending { it.name }
    }

    /** Downloads [backup] and imports it. If it is encrypted, [passphrase] (or the stored one) must open it: else [PassphraseRequired]. */
    suspend fun restore(target: BackupTarget, backup: RemoteBackup, mode: ImportMode, passphrase: String? = null): ImportReport = mutex.withLock {
        val dest = destinationFor(target, settings.currentBackup()) ?: throw BackupException("That destination isn't set up.")
        val temp = File.createTempFile("journal-restore", ".bin", appContext.cacheDir)
        try {
            dest.download(backup, temp)
            try {
                dataManager.importAny({ temp.inputStream() }, mode, backup.name, passphrase ?: secrets.get(SecretStore.BACKUP_PASSPHRASE))
            } catch (e: PassphraseRequired) {
                // the stored passphrase was only a guess: ask for the right one rather than saying "wrong" before the person typed anything
                throw if (passphrase == null) PassphraseRequired(wrong = false) else e
            }
        } finally {
            temp.delete()
        }
    }

    // ---- asked for by hand -------------------------------------------------------------------

    /** What came of the last backup started by hand, for the page that waits for it. */
    @Volatile internal var byHand: BackupRun? = null

    /**
     * Backs up and returns when that is done. It is a job of its own, with a notification, and not part of the page that asks for it: a few seconds
     * after an app has left the screen, or the screen has gone off, Android closes its connections, and an upload would break off.
     */
    suspend fun backUpNow(only: BackupTarget? = null): BackupRun? {
        val request = OneTimeWorkRequestBuilder<BackupWorker>()
            .setInputData(workDataOf(BackupWorker.BY_HAND to true, BackupWorker.ONLY to only?.name))
            .build()
        WorkManager.getInstance(appContext).enqueueUniqueWork(BY_HAND_WORK, ExistingWorkPolicy.KEEP, request).await()
        return awaitByHand()
    }

    /** Waits until the backup started by hand is done. Null if there is none, or if Android has restarted the app in between. */
    suspend fun awaitByHand(): BackupRun? {
        byHandWork().first { work -> work.all { it.state.isFinished } }
        return byHand.also { byHand = null }
    }

    suspend fun isRunningByHand(): Boolean = byHandWork().first().any { !it.state.isFinished }

    private fun byHandWork() = WorkManager.getInstance(appContext).getWorkInfosForUniqueWorkFlow(BY_HAND_WORK)

    // ---- scheduling --------------------------------------------------------------------------

    private fun constraints(cfg: BackupSettings) = Constraints.Builder()
        .setRequiredNetworkType(if (cfg.wifiOnly) NetworkType.UNMETERED else NetworkType.CONNECTED)
        .setRequiresBatteryNotLow(true)
        .build()

    /** (Re)applies the schedule for the given settings. */
    fun applySchedule(cfg: BackupSettings) {
        val wm = WorkManager.getInstance(appContext)
        val configured = cfg.anyActive
        autoAfterWriting = configured && cfg.auto == AutoBackup.AFTER_WRITING
        val days = when {
            !configured -> null
            cfg.auto == AutoBackup.DAILY -> 1L
            cfg.auto == AutoBackup.WEEKLY -> 7L
            else -> null
        }
        if (!autoAfterWriting) wm.cancelUniqueWork(AFTER_WRITING_WORK)
        if (days == null) {
            wm.cancelUniqueWork(PERIODIC_WORK)
            return
        }
        val request = PeriodicWorkRequestBuilder<BackupWorker>(days, TimeUnit.DAYS)
            .setConstraints(constraints(cfg))
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
            .build()
        wm.enqueueUniquePeriodicWork(PERIODIC_WORK, ExistingPeriodicWorkPolicy.UPDATE, request)
    }

    /**
     * Called whenever the journal changes. With "soon after I write" selected, queues one backup a few minutes out; changes made
     * while one is already waiting ride along with it, so typing doesn't queue a backup per keystroke.
     */
    fun onDataChanged() {
        if (!autoAfterWriting) return
        val cfgWifi = state.getBoolean("wifi_only", true)
        val request = OneTimeWorkRequestBuilder<BackupWorker>()
            .setInitialDelay(5, TimeUnit.MINUTES)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(if (cfgWifi) NetworkType.UNMETERED else NetworkType.CONNECTED)
                    .setRequiresBatteryNotLow(true).build()
            )
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(appContext).enqueueUniqueWork(AFTER_WRITING_WORK, ExistingWorkPolicy.KEEP, request)
    }

    /** Remembers the Wi-Fi preference where [onDataChanged] can read it without suspending. */
    fun rememberWifiOnly(wifiOnly: Boolean) { state.edit().putBoolean("wifi_only", wifiOnly).apply() }

    companion object {
        const val PERIODIC_WORK = "journal-auto-backup"
        const val AFTER_WRITING_WORK = "journal-backup-after-writing"
        const val BY_HAND_WORK = "journal-backup-by-hand"

        fun formatSize(bytes: Long): String = when {
            bytes >= 1_048_576 -> "%.1f MB".format(bytes / 1_048_576.0)
            bytes >= 1024 -> "%.0f KB".format(bytes / 1024.0)
            else -> "$bytes B"
        }
    }
}

class BackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val backups = (applicationContext as JournalApp).container.backups
        if (inputData.getBoolean(BY_HAND, false)) {
            backups.byHand = null
            try {
                setForeground(getForegroundInfo())
            } catch (e: CancellationException) {
                throw e
            } catch (_: IllegalStateException) {
                // the app has already left the screen, and Android doesn't allow it from there: as a plain job it still has about ten minutes
            }
            val only = inputData.getString(ONLY)?.let { setOf(BackupTarget.valueOf(it)) }
            backups.byHand = backups.runBackup(only = only)
            return Result.success() // what went wrong is on the page, and the person decides when to try again
        }
        val run = backups.runBackup(onlyIfChanged = true)
        return if (run.anyFailure && runAttemptCount < 3) Result.retry() else Result.success()
    }

    override suspend fun getForegroundInfo(): ForegroundInfo {
        val notification = BackupNotification.build(applicationContext)
        return if (Build.VERSION.SDK_INT >= 29) ForegroundInfo(BackupNotification.ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else ForegroundInfo(BackupNotification.ID, notification)
    }

    companion object {
        /** Set for a backup the person has asked for: goes ahead even if nothing has changed. */
        const val BY_HAND = "by_hand"

        /** The one destination it is for, or absent for all of them. */
        const val ONLY = "only"
    }
}
