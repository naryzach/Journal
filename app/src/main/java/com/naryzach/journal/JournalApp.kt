package com.naryzach.journal

import android.app.Application
import android.content.Context
import com.naryzach.journal.core.EntryStat
import com.naryzach.journal.data.JournalRepository
import com.naryzach.journal.data.backup.BackupManager
import com.naryzach.journal.data.db.AppDatabase
import com.naryzach.journal.data.io.DataManager
import com.naryzach.journal.data.io.PdfExporter
import com.naryzach.journal.data.media.ImportedMedia
import com.naryzach.journal.data.media.MediaFiles
import com.naryzach.journal.data.media.VoiceRecorder
import com.naryzach.journal.data.net.PlaceFinder
import com.naryzach.journal.data.net.WeatherClient
import com.naryzach.journal.data.settings.SecretStore
import com.naryzach.journal.data.settings.SettingsRepository
import com.naryzach.journal.lock.LockManager
import com.naryzach.journal.notify.ReminderScheduler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** Something another app sent to Journal ("Share to Journal") that is waiting to become an entry. */
data class SharedContent(val text: String, val subject: String, val photos: List<ImportedMedia>)

/** What MainActivity was asked to do by an intent: a shortcut, a notification tap, or a share. */
sealed interface Incoming {
    data object NewEntry : Incoming
    data class Share(val content: SharedContent) : Incoming
    data class OpenHabit(val habitId: String? = null) : Incoming
}

/** Hand-rolled dependency container: one instance of everything, created with the process. */
class AppContainer(context: Context) {
    val appContext: Context = context.applicationContext
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val db: AppDatabase = AppDatabase.build(context)
    val media = MediaFiles(context)
    val repo = JournalRepository(db, media)
    val habits = com.naryzach.journal.data.HabitRepository(db)
    val settings = SettingsRepository(context)
    val secrets = SecretStore(context)
    val dataManager = DataManager(
        context, db, repo, settings, habits,
        appVersion = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty(),
    )
    val backups = BackupManager(context, repo, dataManager, settings, secrets)
    val lock = LockManager(context, settings, secrets)
    val reminders = ReminderScheduler(context)
    val habitReminders = com.naryzach.journal.notify.HabitReminderScheduler(context, habits)
    val places = PlaceFinder(context)
    val weather = WeatherClient()
    val pdf = PdfExporter(media)
    val recorder = VoiceRecorder(context, media)

    /** Set by MainActivity when an intent wants an entry written; the navigation takes it and clears it. */
    val incoming = MutableStateFlow<Incoming?>(null)

    /** Null until the first read finishes, so a screen can tell "still loading" from "no entries yet". */
    val stats: StateFlow<List<EntryStat>?> = repo.stats.stateIn(appScope, SharingStarted.Eagerly, null)
}

class JournalApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
        val c = container
        c.repo.onChanged = { c.backups.onDataChanged() }
        // writing, deleting or restoring entries fills in (or takes back) the habits that are linked to journaling
        // (a failure here must never take the app down: the habit just stays as it was)
        c.repo.onDaysTouched = { days -> c.appScope.launch { runCatching { c.habits.syncJournal(days) } } }
        c.habits.onJournalSynced = { c.backups.onDataChanged() }
        c.habits.onChanged = {
            c.backups.onDataChanged()
            c.appScope.launch { c.habitReminders.rescheduleAll() }
        }
        c.habits.onHabitCompleted = { habitId ->
            c.habitReminders.dismissNotification(habitId)
        }
        c.habits.onHabitRemoved = { habitId ->
            c.habitReminders.cancel(habitId)
            c.habitReminders.dismissNotification(habitId)
        }

        c.appScope.launch {
            c.repo.ensureDefaults()
            c.repo.purgeExpiredTrash()
            c.repo.sweepOrphanMedia()
            val s = c.settings.current()
            c.reminders.apply(s)
            c.habitReminders.rescheduleAll()
        }
        // keep the backup schedule and the reminder in step with their settings
        c.settings.backup.distinctUntilChanged { a, b -> a.auto == b.auto && a.wifiOnly == b.wifiOnly && a.anyActive == b.anyActive }
            .onEach { c.backups.rememberWifiOnly(it.wifiOnly); c.backups.applySchedule(it) }
            .launchIn(c.appScope)
        c.settings.settings.distinctUntilChanged { a, b -> a.reminderEnabled == b.reminderEnabled && a.reminder == b.reminder }
            .onEach { c.reminders.apply(it) }
            .launchIn(c.appScope)
    }
}
