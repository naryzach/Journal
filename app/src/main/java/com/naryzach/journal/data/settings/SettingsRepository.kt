package com.naryzach.journal.data.settings

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.doublePreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "settings")

class SettingsRepository(private val context: Context) {
    private val store get() = context.dataStore

    private object K {
        val theme = stringPreferencesKey("theme")
        val textSize = stringPreferencesKey("text_size")
        val serif = booleanPreferencesKey("serif")
        val defaultJournal = stringPreferencesKey("default_journal")
        val weekStart = intPreferencesKey("week_start")
        val prompts = booleanPreferencesKey("show_prompts")
        val weather = booleanPreferencesKey("weather_lookup")
        val nudge = booleanPreferencesKey("backup_nudge_dismissed")

        val lockMode = stringPreferencesKey("lock_mode")
        val lockBio = booleanPreferencesKey("lock_biometric")
        val lockTimeout = stringPreferencesKey("lock_timeout")
        val secure = booleanPreferencesKey("lock_secure_screen")

        val remOn = booleanPreferencesKey("rem_enabled")
        val remHour = intPreferencesKey("rem_hour")
        val remMin = intPreferencesKey("rem_minute")
        val remDays = intPreferencesKey("rem_days")
        val remSkip = booleanPreferencesKey("rem_skip_if_written")

        val bAuto = stringPreferencesKey("bk_auto")
        val bWifi = booleanPreferencesKey("bk_wifi_only")
        val bKeep = intPreferencesKey("bk_keep_last")
        val bMedia = booleanPreferencesKey("bk_include_media")
        val bEncrypt = booleanPreferencesKey("bk_encrypt")

        val fOn = booleanPreferencesKey("bk_folder_on")
        val fUri = stringPreferencesKey("bk_folder_uri")
        val fLabel = stringPreferencesKey("bk_folder_label")
        val fAt = longPreferencesKey("bk_folder_last_at")
        val fOk = booleanPreferencesKey("bk_folder_last_ok")
        val fMsg = stringPreferencesKey("bk_folder_last_msg")

        val wOn = booleanPreferencesKey("bk_webdav_on")
        val wUrl = stringPreferencesKey("bk_webdav_url")
        val wUser = stringPreferencesKey("bk_webdav_user")
        val wFolder = stringPreferencesKey("bk_webdav_folder")
        val wCert = stringPreferencesKey("bk_webdav_cert")
        val wAt = longPreferencesKey("bk_webdav_last_at")
        val wOk = booleanPreferencesKey("bk_webdav_last_ok")
        val wMsg = stringPreferencesKey("bk_webdav_last_msg")
    }

    val settings: Flow<AppSettings> = store.data.map { it.toSettings() }
    val backup: Flow<BackupSettings> = store.data.map { it.toBackup() }

    suspend fun current(): AppSettings = settings.first()
    suspend fun currentBackup(): BackupSettings = backup.first()

    private inline fun <reified E : Enum<E>> Preferences.enum(key: Preferences.Key<String>, default: E): E =
        this[key]?.let { n -> enumValues<E>().firstOrNull { it.name == n } } ?: default

    private fun Preferences.toSettings() = AppSettings(
        theme = enum(K.theme, ThemeMode.SYSTEM),
        textSize = enum(K.textSize, TextSize.NORMAL),
        serif = this[K.serif] ?: true,
        defaultJournalId = this[K.defaultJournal] ?: "",
        weekStart = (this[K.weekStart] ?: 0).coerceIn(0, 7),
        showPrompts = this[K.prompts] ?: true,
        weatherLookup = this[K.weather] ?: false,
        lockMode = enum(K.lockMode, LockMode.OFF),
        lockBiometric = this[K.lockBio] ?: true,
        lockTimeout = enum(K.lockTimeout, LockTimeout.ONE_MIN),
        secureScreen = this[K.secure] ?: false,
        reminderEnabled = this[K.remOn] ?: false,
        reminderHour = (this[K.remHour] ?: 20).coerceIn(0, 23),
        reminderMinute = (this[K.remMin] ?: 0).coerceIn(0, 59),
        reminderDays = this[K.remDays] ?: 0b1111111,
        reminderSkipIfWritten = this[K.remSkip] ?: true,
        backupNudgeDismissed = this[K.nudge] ?: false,
    )

    private fun Preferences.toBackup() = BackupSettings(
        folder = FolderTarget(
            enabled = this[K.fOn] ?: false,
            uri = this[K.fUri] ?: "",
            label = this[K.fLabel] ?: "",
            lastAt = this[K.fAt] ?: 0L,
            lastOk = this[K.fOk] ?: true,
            lastMessage = this[K.fMsg] ?: "",
        ),
        webDav = WebDavTarget(
            enabled = this[K.wOn] ?: false,
            url = this[K.wUrl] ?: "",
            user = this[K.wUser] ?: "",
            folder = this[K.wFolder] ?: "Journal",
            trustedCertSha256 = this[K.wCert] ?: "",
            lastAt = this[K.wAt] ?: 0L,
            lastOk = this[K.wOk] ?: true,
            lastMessage = this[K.wMsg] ?: "",
        ),
        auto = enum(K.bAuto, AutoBackup.OFF),
        wifiOnly = this[K.bWifi] ?: true,
        keepLast = (this[K.bKeep] ?: 7).coerceIn(1, 365),
        includeMedia = this[K.bMedia] ?: true,
        encrypt = this[K.bEncrypt] ?: false,
    )

    // ---- general -----------------------------------------------------------------------------

    suspend fun update(transform: (AppSettings) -> AppSettings) {
        store.edit { prefs ->
            val s = transform(prefs.toSettings())
            prefs[K.theme] = s.theme.name
            prefs[K.textSize] = s.textSize.name
            prefs[K.serif] = s.serif
            prefs[K.defaultJournal] = s.defaultJournalId
            prefs[K.weekStart] = s.weekStart
            prefs[K.prompts] = s.showPrompts
            prefs[K.weather] = s.weatherLookup
            prefs[K.nudge] = s.backupNudgeDismissed
            prefs[K.lockMode] = s.lockMode.name
            prefs[K.lockBio] = s.lockBiometric
            prefs[K.lockTimeout] = s.lockTimeout.name
            prefs[K.secure] = s.secureScreen
            prefs[K.remOn] = s.reminderEnabled
            prefs[K.remHour] = s.reminderHour
            prefs[K.remMin] = s.reminderMinute
            prefs[K.remDays] = s.reminderDays
            prefs[K.remSkip] = s.reminderSkipIfWritten
        }
    }

    suspend fun updateBackup(transform: (BackupSettings) -> BackupSettings) {
        store.edit { prefs ->
            val b = transform(prefs.toBackup())
            prefs[K.bAuto] = b.auto.name
            prefs[K.bWifi] = b.wifiOnly
            prefs[K.bKeep] = b.keepLast.coerceIn(1, 365)
            prefs[K.bMedia] = b.includeMedia
            prefs[K.bEncrypt] = b.encrypt
            prefs[K.fOn] = b.folder.enabled
            prefs[K.fUri] = b.folder.uri
            prefs[K.fLabel] = b.folder.label
            prefs[K.fAt] = b.folder.lastAt
            prefs[K.fOk] = b.folder.lastOk
            prefs[K.fMsg] = b.folder.lastMessage
            prefs[K.wOn] = b.webDav.enabled
            prefs[K.wUrl] = b.webDav.url
            prefs[K.wUser] = b.webDav.user
            prefs[K.wFolder] = b.webDav.folder
            prefs[K.wCert] = b.webDav.trustedCertSha256
            prefs[K.wAt] = b.webDav.lastAt
            prefs[K.wOk] = b.webDav.lastOk
            prefs[K.wMsg] = b.webDav.lastMessage
        }
    }

    // ---- portable snapshot (goes into a full backup) ------------------------------------------

    /** Preferences that are about the writing experience, as typed strings. Backup destinations and lock settings stay on the device. */
    suspend fun snapshot(): Map<String, String> =
        store.data.first().asMap().entries
            .filter { isPortable(it.key.name) }
            .mapNotNull { (key, value) ->
                val typed = when (value) {
                    is String -> "s:$value"
                    is Int -> "i:$value"
                    is Boolean -> "b:$value"
                    is Double -> "d:$value"
                    is Long -> "l:$value"
                    else -> return@mapNotNull null
                }
                key.name to typed
            }.toMap()

    suspend fun restoreSnapshot(snapshot: Map<String, String>) {
        store.edit { prefs ->
            for ((name, typed) in snapshot) {
                if (!isPortable(name) || typed.length < 2) continue
                val body = typed.substring(2)
                when (typed[0]) {
                    's' -> prefs[stringPreferencesKey(name)] = body
                    'i' -> body.toIntOrNull()?.let { prefs[intPreferencesKey(name)] = it }
                    'b' -> prefs[booleanPreferencesKey(name)] = body.toBoolean()
                    'd' -> body.toDoubleOrNull()?.let { prefs[doublePreferencesKey(name)] = it }
                    'l' -> body.toLongOrNull()?.let { prefs[longPreferencesKey(name)] = it }
                }
            }
        }
    }

    private fun isPortable(name: String) = !name.startsWith("bk_") && !name.startsWith("lock_") && name != "default_journal" && name != "backup_nudge_dismissed"
}
