package com.naryzach.journal.data.backup

import com.naryzach.journal.data.settings.BackupSettings
import java.text.DateFormat
import java.util.Date

/** One line describing where backups go and how the last ones went, for the settings list. */
object BackupSettingsSummary {
    fun describe(b: BackupSettings, now: Long = System.currentTimeMillis()): String {
        val where = buildList {
            if (b.webDav.isActive) add("NAS")
            if (b.folder.isActive) add("Cloud / folder")
        }
        if (where.isEmpty()) return "Not set up"
        val last = listOfNotNull(
            b.folder.takeIf { it.isActive && it.lastAt > 0 }?.let { it.lastAt to it.lastOk },
            b.webDav.takeIf { it.isActive && it.lastAt > 0 }?.let { it.lastAt to it.lastOk },
        )
        val failed = last.any { !it.second }
        val tail = when {
            last.isEmpty() -> "no backup yet"
            failed -> "last backup failed"
            else -> "last ${ago(now - last.minOf { it.first })}"
        }
        return where.joinToString(" + ") + " · " + tail
    }

    fun ago(ms: Long): String = when {
        ms < 90_000 -> "just now"
        ms < 3_600_000 -> "${ms / 60_000} min ago"
        ms < 86_400_000 -> "${ms / 3_600_000} h ago"
        else -> "${ms / 86_400_000} d ago"
    }

    fun whenText(millis: Long): String = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(millis))
}
