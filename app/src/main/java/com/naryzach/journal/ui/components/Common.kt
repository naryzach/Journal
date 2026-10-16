package com.naryzach.journal.ui.components

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewmodel.compose.viewModel
import com.naryzach.journal.AppContainer
import com.naryzach.journal.JournalApp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Creates a ViewModel wired to the app's hand-rolled dependency container. */
@Composable
inline fun <reified VM : ViewModel> appViewModel(key: String? = null, crossinline create: (AppContainer) -> VM): VM {
    val container = (LocalContext.current.applicationContext as JournalApp).container
    return viewModel(
        key = key,
        factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T = create(container) as T
        },
    )
}

@Composable
fun container(): AppContainer = (LocalContext.current.applicationContext as JournalApp).container

/** Opens links without ever crashing: an address nothing can open is just ignored. */
class SafeUriHandler(private val context: Context) : UriHandler {
    override fun openUri(uri: String) {
        val fixed = if (uri.contains("://") || uri.startsWith("mailto:") || uri.startsWith("tel:")) uri else "https://$uri"
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(fixed)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: ActivityNotFoundException) {
            // nothing on this phone opens it
        } catch (e: SecurityException) {
        }
    }
}

/** The one card style of the app: a softly tinted surface, no outline. */
@Composable
fun AppCard(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    shape: Shape = RoundedCornerShape(18.dp),
    color: Color = MaterialTheme.colorScheme.surfaceContainer,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = CardDefaults.cardColors(containerColor = color)
    if (onClick != null) Card(onClick = onClick, modifier = modifier, shape = shape, colors = colors, content = content)
    else Card(modifier = modifier, shape = shape, colors = colors, content = content)
}

object Fmt {
    private val zone get() = ZoneId.systemDefault()
    private val dateFmt get() = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
    private val timeFmt get() = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
    private val fullDateFmt get() = DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL)
    private val monthYear = DateTimeFormatter.ofPattern("MMMM yyyy")
    private val weekdayShort = DateTimeFormatter.ofPattern("EEE")
    private val weekdayYearFmt = DateTimeFormatter.ofPattern("EEE, MMM d, yyyy")

    fun date(millis: Long, zoneId: ZoneId = zone): String = dateFmt.format(Instant.ofEpochMilli(millis).atZone(zoneId))
    fun time(millis: Long, zoneId: ZoneId = zone): String = timeFmt.format(Instant.ofEpochMilli(millis).atZone(zoneId))
    fun dateTime(millis: Long, zoneId: ZoneId = zone): String = "${date(millis, zoneId)}  ${time(millis, zoneId)}"
    fun fullDate(date: LocalDate): String = fullDateFmt.format(date)
    fun monthYear(date: LocalDate): String = monthYear.format(date)
    fun weekday(date: LocalDate): String = weekdayShort.format(date).uppercase()
    fun weekdayYear(date: LocalDate): String = weekdayYearFmt.format(date)
    fun zone(id: String): ZoneId = runCatching { ZoneId.of(id) }.getOrDefault(zone)

    /** "Today", "Yesterday", or "Thu, Oct 8, 2026". */
    fun relativeDay(date: LocalDate): String {
        val today = LocalDate.now(zone)
        return when (date) {
            today -> "Today"
            today.minusDays(1) -> "Yesterday"
            else -> weekdayYear(date)
        }
    }

    /** "1 day", "3 days", "1 entry", "2 entries". */
    fun count(n: Int, noun: String): String {
        if (n == 1) return "$n $noun"
        val plural = if (noun.endsWith("y") && noun.length > 1 && noun[noun.length - 2] !in "aeiou") noun.dropLast(1) + "ies" else noun + "s"
        return "$n $plural"
    }

    fun words(n: Int): String = if (n >= 10_000) "%.1fk".format(n / 1000.0) else "%,d".format(n)

    fun duration(ms: Long): String {
        val s = (ms / 1000).coerceAtLeast(0)
        return "%d:%02d".format(s / 60, s % 60)
    }

    fun size(bytes: Long): String = when {
        bytes >= 1_073_741_824 -> "%.1f GB".format(bytes / 1_073_741_824.0)
        bytes >= 1_048_576 -> "%.1f MB".format(bytes / 1_048_576.0)
        bytes >= 1024 -> "%.0f KB".format(bytes / 1024.0)
        else -> "$bytes B"
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(
        text, modifier.padding(top = 22.dp, bottom = 8.dp),
        style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
    )
}

@Composable
fun StatTile(label: String, value: String, modifier: Modifier = Modifier, sub: String? = null, onClick: (() -> Unit)? = null, accent: Color? = null) {
    val content: @Composable ColumnScope.() -> Unit = {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) {
            Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            FitText(value, MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum", color = accent ?: MaterialTheme.colorScheme.onSurface))
            if (sub != null) Text(sub, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
    }
    AppCard(modifier, onClick, shape = RoundedCornerShape(16.dp), content = content)
}

/** Tiles in rows of [perRow]; a short last row is padded so tiles keep one size. */
@Composable
fun StatGrid(tiles: List<@Composable (Modifier) -> Unit>, modifier: Modifier = Modifier, perRow: Int = 2) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        tiles.chunked(perRow).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                row.forEach { tile -> tile(Modifier.weight(1f)) }
                repeat(perRow - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** One line of text that shrinks until it fits its width, so a long value is never cut off. */
@Composable
fun FitText(text: String, style: TextStyle, modifier: Modifier = Modifier, minSize: TextUnit = 11.sp) {
    var size by remember(text, style.fontSize) { mutableStateOf(style.fontSize) }
    Text(
        text, modifier, style = style.copy(fontSize = size), maxLines = 1, softWrap = false,
        onTextLayout = { if (it.didOverflowWidth && size > minSize) size = (size.value * 0.92f).sp },
    )
}

@Composable
fun EmptyState(icon: ImageVector, title: String, body: String, modifier: Modifier = Modifier, action: (@Composable () -> Unit)? = null) {
    Column(
        modifier.fillMaxWidth().padding(32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(icon, null, Modifier.size(48.dp), tint = MaterialTheme.colorScheme.outline)
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
        Text(body, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        if (action != null) { Spacer(Modifier.size(4.dp)); action() }
    }
}

@Composable
fun ConfirmDialog(
    title: String,
    message: String,
    confirmLabel: String,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
    destructive: Boolean = false,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { Text(message) },
        confirmButton = {
            TextButton(onClick = { onConfirm(); onDismiss() }) {
                Text(confirmLabel, color = if (destructive) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

@Composable
fun TextInputDialog(
    title: String,
    initial: String,
    label: String,
    confirmLabel: String = "Save",
    singleLine: Boolean = true,
    onConfirm: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    var text by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { OutlinedTextField(text, { text = it }, label = { Text(label) }, singleLine = singleLine, modifier = Modifier.fillMaxWidth()) },
        confirmButton = { TextButton(onClick = { onConfirm(text.trim()); onDismiss() }, enabled = text.isNotBlank() || !singleLine) { Text(confirmLabel) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

@Composable
fun SwitchRow(label: String, checked: Boolean, summary: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(enabled = enabled) { onChange(!checked) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(end = 12.dp)) {
            Text(label, color = if (enabled) Color.Unspecified else MaterialTheme.colorScheme.outline)
            if (summary != null) Text(summary, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(checked, onChange, enabled = enabled)
    }
}

@Composable
fun OptionRow(selected: Boolean, label: String, summary: String? = null, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick), verticalAlignment = Alignment.CenterVertically) {
        RadioButton(selected, onClick)
        Column(Modifier.padding(vertical = 6.dp)) {
            Text(label)
            if (summary != null) Text(summary, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** A tappable settings line: title, current value / summary underneath, optional trailing content. */
@Composable
fun SettingRow(title: String, summary: String? = null, onClick: (() -> Unit)? = null, trailing: (@Composable () -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).padding(end = 8.dp)) {
            Text(title)
            if (summary != null) Text(summary, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        trailing?.invoke()
    }
}

@Composable
fun Pill(text: String, color: Color, modifier: Modifier = Modifier) {
    Box(modifier.clip(CircleShape).background(color.copy(alpha = 0.16f)).padding(horizontal = 10.dp, vertical = 4.dp)) {
        Text(text, style = MaterialTheme.typography.labelMedium, color = color, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun CenteredProgress() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        androidx.compose.material3.CircularProgressIndicator()
    }
}
