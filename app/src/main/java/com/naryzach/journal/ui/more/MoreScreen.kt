package com.naryzach.journal.ui.more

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
import androidx.compose.material.icons.automirrored.filled.Label
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.NoteAdd
import androidx.compose.material.icons.filled.Alarm
import androidx.compose.material.icons.filled.CloudSync
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.ImportExport
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.data.backup.BackupSettingsSummary
import com.naryzach.journal.data.db.PersonCount
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.data.settings.BackupSettings
import com.naryzach.journal.data.settings.LockMode
import com.naryzach.journal.ui.components.container
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MoreScreen(nav: (String) -> Unit) {
    val c = container()
    val s by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
    val b by c.settings.backup.collectAsStateWithLifecycle(initialValue = BackupSettings())
    val trash by c.repo.trashCount.collectAsStateWithLifecycle(initialValue = 0)
    val journals by c.repo.journals.collectAsStateWithLifecycle(initialValue = emptyList())
    val tags by c.repo.tagCounts.collectAsStateWithLifecycle(initialValue = emptyList())
    val people by c.repo.peopleCounts.collectAsStateWithLifecycle(initialValue = emptyList())

    val context = LocalContext.current
    val version = remember { runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty() }

    Scaffold(topBar = { TopAppBar(title = { Text("More", fontWeight = FontWeight.SemiBold) }) }) { padding ->
        Column(Modifier.padding(padding).verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
            Group("Writing")
            Item(Icons.AutoMirrored.Filled.MenuBook, "Journals", "${journals.size} ${if (journals.size == 1) "journal" else "journals"}") { nav("settings/journals") }
            Item(Icons.Outlined.Person, "People", "${people.size} mentioned") { nav("settings/people") }
            Item(Icons.AutoMirrored.Filled.Label, "Tags", "${tags.size} in use") { nav("settings/tags") }
            Item(Icons.AutoMirrored.Filled.NoteAdd, "Templates", "Daily reflection, gratitude, weekly review and your own") { nav("settings/templates") }
            Item(
                Icons.Filled.Alarm, "Reminders",
                if (s.reminderEnabled) "Writing at ${LocalTime.of(s.reminderHour, s.reminderMinute).format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))}, plus habits" else "Writing & habits",
            ) { nav("settings/reminder") }

            Group("Protect")
            Item(Icons.Filled.Lock, "App lock", when (s.lockMode) { LockMode.OFF -> "Off"; LockMode.DEVICE -> "Phone lock"; LockMode.PIN -> "Journal PIN" }) { nav("settings/security") }
            Item(Icons.Filled.CloudSync, "Backup", BackupSettingsSummary.describe(b)) { nav("settings/backup") }

            Group("Your data")
            Item(Icons.Filled.ImportExport, "Import & export", "PDF, Markdown, Day One, full backup files") { nav("settings/data") }
            Item(Icons.Filled.Delete, "Trash", if (trash == 0) "Empty" else "$trash ${if (trash == 1) "entry" else "entries"}, removed after 30 days") { nav("trash") }

            Group("App")
            Item(Icons.Filled.Palette, "Appearance & writing", "Theme, text size, font, weather") { nav("settings/appearance") }
            Item(Icons.Filled.Info, "About", "v$version • ${context.packageName}") { nav("settings/about") }
        }
    }
}

@Composable
private fun Group(title: String) {
    Text(title, Modifier.padding(start = 20.dp, top = 20.dp, bottom = 4.dp), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold)
}

@Composable
private fun Item(icon: ImageVector, title: String, summary: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 20.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Icon(icon, null, Modifier.size(24.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Column(Modifier.weight(1f)) {
            Text(title)
            Text(summary, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
