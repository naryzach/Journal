package com.naryzach.journal.ui.components

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaPlayer
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.max

/** Decoded pictures, kept by file and size so scrolling a long timeline doesn't decode the same photo again and again. */
object ThumbCache {
    private val cache = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 6).toInt().coerceAtMost(64 * 1024 * 1024)) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

    fun key(file: File, px: Int) = "${file.path}@$px"
    fun get(file: File, px: Int): Bitmap? = cache.get(key(file, px))

    suspend fun load(file: File, px: Int): Bitmap? {
        get(file, px)?.let { return it }
        return withContext(Dispatchers.IO) {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, bounds)
            if (bounds.outWidth <= 0) return@withContext null
            var sample = 1
            while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= px) sample *= 2
            val bmp = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
            if (bmp != null) cache.put(key(file, px), bmp)
            bmp
        }
    }
}

@Composable
fun rememberPicture(file: File?, px: Int): ImageBitmap? {
    var bitmap by remember(file?.path, px) { mutableStateOf(file?.let { ThumbCache.get(it, px)?.asImageBitmap() }) }
    LaunchedEffect(file?.path, px) {
        if (bitmap == null && file != null && file.exists()) bitmap = ThumbCache.load(file, px)?.asImageBitmap()
    }
    return bitmap
}

/** A picture from the journal, cropped to its box. Shows a quiet placeholder while it loads (or if the file is gone). */
@Composable
fun PhotoThumb(file: File?, modifier: Modifier = Modifier, px: Int = 400, contentScale: ContentScale = ContentScale.Crop, description: String? = null) {
    val bmp = rememberPicture(file, px)
    Box(modifier.background(MaterialTheme.colorScheme.surfaceContainerHigh)) {
        if (bmp != null) Image(bmp, description, Modifier.matchParentSize(), contentScale = contentScale)
    }
}

/** One MediaPlayer for the whole app: starting a voice note stops the one that was playing. */
object AudioController {
    private var player: MediaPlayer? = null
    val current = MutableStateFlow<String?>(null)

    fun positionMs(): Int = runCatching { player?.currentPosition ?: 0 }.getOrDefault(0)
    fun durationMs(): Int = runCatching { player?.duration ?: 0 }.getOrDefault(0)

    fun toggle(id: String, file: File) {
        if (current.value == id) { stop(); return }
        stop()
        try {
            val p = MediaPlayer()
            p.setDataSource(file.path)
            p.setOnCompletionListener { stop() }
            p.setOnErrorListener { _, _, _ -> stop(); true }
            p.prepare()
            p.start()
            player = p
            current.value = id
        } catch (e: Exception) {
            stop()
        }
    }

    fun stop() {
        runCatching { player?.stop() }
        runCatching { player?.release() }
        player = null
        current.value = null
    }
}

@Composable
fun AudioRow(id: String, file: File, durationMs: Long, modifier: Modifier = Modifier, onRemove: (() -> Unit)? = null) {
    val playingId by AudioController.current.collectAsStateWithLifecycle()
    val playing = playingId == id
    var progress by remember { mutableIntStateOf(0) }
    LaunchedEffect(playing) {
        while (playing) {
            val total = AudioController.durationMs().takeIf { it > 0 } ?: durationMs.toInt()
            progress = if (total > 0) (AudioController.positionMs() * 1000L / total).toInt() else 0
            delay(150)
        }
        progress = 0
    }
    DisposableEffect(Unit) { onDispose { if (AudioController.current.value == id) AudioController.stop() } }
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.surfaceContainer).padding(horizontal = 6.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton({ AudioController.toggle(id, file) }) {
            Icon(if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playing) "Pause" else "Play", tint = MaterialTheme.colorScheme.primary)
        }
        Box(Modifier.weight(1f).padding(horizontal = 4.dp)) {
            LinearProgressIndicator(progress = { progress / 1000f }, Modifier.fillMaxWidth().size(width = 0.dp, height = 4.dp).clip(RoundedCornerShape(2.dp)))
        }
        Text(Fmt.duration(durationMs), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 8.dp))
        if (onRemove != null) IconButton(onRemove) { Icon(Icons.Filled.Close, "Remove voice note") }
    }
}
