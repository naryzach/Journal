package com.naryzach.journal.data.settings

import com.naryzach.journal.core.ReminderSchedule

enum class ThemeMode(val label: String) { SYSTEM("System"), LIGHT("Light"), DARK("Dark") }

enum class LockMode(val label: String) {
    OFF("Off"),
    DEVICE("Phone lock (fingerprint, face or screen lock)"),
    PIN("Journal PIN"),
}

enum class LockTimeout(val label: String, val seconds: Int) {
    IMMEDIATELY("Immediately", 0),
    ONE_MIN("After 1 minute", 60),
    FIVE_MIN("After 5 minutes", 300),
    THIRTY_MIN("After 30 minutes", 1800),
}

/** How big the writing text is, as a multiplier on the normal size. */
enum class TextSize(val label: String, val scale: Float) {
    SMALL("Small", 0.9f), NORMAL("Normal", 1f), LARGE("Large", 1.15f), HUGE("Extra large", 1.3f)
}

data class AppSettings(
    val theme: ThemeMode = ThemeMode.SYSTEM,
    val textSize: TextSize = TextSize.NORMAL,
    /** Serif letters for entries (it reads like a book); off = the system font. */
    val serif: Boolean = true,
    val defaultJournalId: String = "",
    /** 0 = follow the phone's locale, otherwise java.time.DayOfWeek value (1 = Monday ... 7 = Sunday). */
    val weekStart: Int = 0,
    val showPrompts: Boolean = true,
    /** Add the weather (from Open-Meteo, using the place's coordinates) when a location is added to an entry. */
    val weatherLookup: Boolean = false,

    val lockMode: LockMode = LockMode.OFF,
    val lockBiometric: Boolean = true,
    val lockTimeout: LockTimeout = LockTimeout.ONE_MIN,
    /** Blank the app in the recent-apps switcher and block screenshots. */
    val secureScreen: Boolean = false,

    val reminderEnabled: Boolean = false,
    val reminderHour: Int = 20,
    val reminderMinute: Int = 0,
    val reminderDays: Int = ReminderSchedule.ALL_DAYS,
    val reminderSkipIfWritten: Boolean = true,

    val backupNudgeDismissed: Boolean = false,
) {
    val reminder get() = ReminderSchedule(reminderHour, reminderMinute, reminderDays)
}

enum class AutoBackup(val label: String) {
    OFF("Off"),
    AFTER_WRITING("Soon after I write"),
    DAILY("Daily"),
    WEEKLY("Weekly"),
}

/** Backup to a folder the person picked with the system picker: Google Drive, OneDrive, Dropbox, Nextcloud, the phone... */
data class FolderTarget(
    val enabled: Boolean = false,
    val uri: String = "",
    val label: String = "",
    val lastAt: Long = 0L,
    val lastOk: Boolean = true,
    val lastMessage: String = "",
) {
    val isConfigured get() = uri.isNotBlank()
    val isActive get() = enabled && isConfigured
}

/** Backup to a NAS (or any server) over WebDAV. The password lives in the SecretStore, not here. */
data class WebDavTarget(
    val enabled: Boolean = false,
    val url: String = "",
    val user: String = "",
    val folder: String = "Journal",
    /** SHA-256 of a self-signed certificate the person chose to trust ("" = normal validation). */
    val trustedCertSha256: String = "",
    val lastAt: Long = 0L,
    val lastOk: Boolean = true,
    val lastMessage: String = "",
) {
    val isConfigured get() = url.isNotBlank()
    val isActive get() = enabled && isConfigured
}

data class BackupSettings(
    val folder: FolderTarget = FolderTarget(),
    val webDav: WebDavTarget = WebDavTarget(),
    val auto: AutoBackup = AutoBackup.OFF,
    val wifiOnly: Boolean = true,
    val keepLast: Int = 7,
    /** Photos and voice notes in the backup. Off makes much smaller backups that hold only the writing. */
    val includeMedia: Boolean = true,
    /** Encrypt backups with the passphrase held in the SecretStore. */
    val encrypt: Boolean = false,
) {
    val anyActive get() = folder.isActive || webDav.isActive
}
