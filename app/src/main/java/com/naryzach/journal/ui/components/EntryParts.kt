package com.naryzach.journal.ui.components

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.SentimentDissatisfied
import androidx.compose.material.icons.filled.SentimentNeutral
import androidx.compose.material.icons.filled.SentimentSatisfied
import androidx.compose.material.icons.filled.SentimentVeryDissatisfied
import androidx.compose.material.icons.filled.SentimentVerySatisfied
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.naryzach.journal.core.MOOD_NAMES
import com.naryzach.journal.data.EntryItem
import com.naryzach.journal.ui.theme.extra
import com.naryzach.journal.ui.theme.writing

fun moodIcon(level: Int): ImageVector = when (level) {
    1 -> Icons.Filled.SentimentVeryDissatisfied
    2 -> Icons.Filled.SentimentDissatisfied
    3 -> Icons.Filled.SentimentNeutral
    4 -> Icons.Filled.SentimentSatisfied
    else -> Icons.Filled.SentimentVerySatisfied
}

@Composable
fun moodColor(level: Int): Color = MaterialTheme.extra.mood[level.coerceIn(1, 5)]

@Composable
fun MoodIcon(level: Int, modifier: Modifier = Modifier, size: Dp = 18.dp) {
    if (level in 1..5) Icon(moodIcon(level), MOOD_NAMES[level], modifier.size(size), tint = moodColor(level))
}

/** Five faces; tapping the chosen one again clears it. */
@Composable
fun MoodPicker(value: Int, onChange: (Int) -> Unit, modifier: Modifier = Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        for (level in 1..5) {
            val on = value == level
            val c = moodColor(level)
            Box(
                Modifier.size(44.dp).clip(CircleShape)
                    .background(if (on) c.copy(alpha = 0.22f) else Color.Transparent)
                    .border(if (on) 2.dp else 1.dp, if (on) c else MaterialTheme.colorScheme.outlineVariant, CircleShape)
                    .clickable { onChange(if (on) 0 else level) },
                contentAlignment = Alignment.Center,
            ) { Icon(moodIcon(level), MOOD_NAMES[level], Modifier.size(26.dp), tint = if (on) c else MaterialTheme.colorScheme.onSurfaceVariant) }
        }
    }
}

@Composable
fun TagChip(tag: String, modifier: Modifier = Modifier, selected: Boolean = false, onClick: (() -> Unit)? = null, trailing: (@Composable () -> Unit)? = null) {
    val bg = if (selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHigh
    val fg = if (selected) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant
    val display = if (tag.startsWith("#") || tag.startsWith("+")) tag else "#$tag"
    Row(
        modifier.clip(RoundedCornerShape(50)).background(bg).then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 10.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (selected) Icon(Icons.Filled.Check, null, Modifier.size(14.dp), tint = fg)
        Text(display, style = MaterialTheme.typography.labelMedium, color = fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
        trailing?.invoke()
    }
}

@Composable
fun PersonChip(person: String, modifier: Modifier = Modifier, selected: Boolean = false, onClick: (() -> Unit)? = null, trailing: (@Composable () -> Unit)? = null) {
    val bg = if (selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHigh
    val fg = if (selected) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant
    Row(
        modifier.clip(RoundedCornerShape(50)).background(bg).then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 10.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (selected) {
            Icon(Icons.Filled.Check, null, Modifier.size(14.dp), tint = fg)
        } else if (!person.startsWith("+")) {
            Icon(Icons.Outlined.Person, null, Modifier.size(14.dp), tint = fg)
        }
        Text(person, style = MaterialTheme.typography.labelMedium, color = fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
        trailing?.invoke()
    }
}

@Composable
fun ColorDot(color: Color, modifier: Modifier = Modifier, size: Dp = 10.dp) {
    Box(modifier.size(size).clip(CircleShape).background(color))
}

/** The date block on the left of a timeline card: big day number over the weekday. */
@Composable
fun DateBadge(dayOfMonth: Int, weekday: String, modifier: Modifier = Modifier) {
    Column(modifier.width(44.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text("$dayOfMonth", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
        Text(weekday, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
fun EntryCard(
    item: EntryItem,
    photoFile: java.io.File?,
    modifier: Modifier = Modifier,
    journalColor: Color? = null,
    selected: Boolean = false,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null,
) {
    val w = MaterialTheme.writing
    val bg = if (selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainer
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(bg)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(start = 8.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        DateBadge(item.date.dayOfMonth, Fmt.weekday(item.date))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (journalColor != null) ColorDot(journalColor, size = 8.dp)
                Text(
                    Fmt.time(item.createdAt, Fmt.zone(item.zoneId)),
                    style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (item.starred) Icon(Icons.Filled.Star, "Favorite", Modifier.size(14.dp), tint = MaterialTheme.colorScheme.tertiary)
                MoodIcon(item.mood, size = 16.dp)
            }
            if (item.title.isNotBlank()) {
                Text(item.title, style = MaterialTheme.typography.titleMedium.copy(fontFamily = w.family), fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            if (item.preview.isNotBlank()) {
                Text(item.preview, style = MaterialTheme.typography.bodyMedium.copy(fontFamily = w.family), color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = if (item.title.isBlank()) 4 else 2, overflow = TextOverflow.Ellipsis)
            } else if (item.title.isBlank()) {
                Text(if (item.photoCount > 0) "Photo" else if (item.audioCount > 0) "Voice note" else "Empty entry", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.outline)
            }
            val hasMeta = item.photoCount > 0 || item.audioCount > 0 || item.placeName.isNotBlank() || item.people.isNotEmpty() || item.tags.isNotEmpty()
            if (hasMeta) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                if (item.photoCount > 0) Meta(Icons.Filled.Image, "${item.photoCount}")
                if (item.audioCount > 0) Meta(Icons.Filled.GraphicEq, "${item.audioCount}")
                if (item.placeName.isNotBlank()) Meta(Icons.Filled.Place, item.placeName)
                item.people.take(2).forEach { Meta(Icons.Outlined.Person, it) }
                if (item.people.size > 2) Meta(Icons.Outlined.Person, "+${item.people.size - 2}")
                item.tags.take(3).forEach { Text("#$it", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary) }
                if (item.tags.size > 3) Text("+${item.tags.size - 3}", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        if (photoFile != null) PhotoThumb(photoFile, Modifier.size(72.dp).clip(RoundedCornerShape(12.dp)), px = 220)
    }
}

@Composable
private fun Meta(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        Icon(icon, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
