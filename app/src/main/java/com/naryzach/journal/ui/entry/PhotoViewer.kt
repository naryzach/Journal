package com.naryzach.journal.ui.entry

import android.content.Intent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.data.db.AttachmentKind
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.components.rememberPicture
import kotlinx.coroutines.flow.map

@Composable
fun PhotoViewer(entryId: String, startIndex: Int, onBack: () -> Unit) {
    val c = container()
    val context = LocalContext.current
    val photos by remember(entryId) { c.repo.observeDraft(entryId).map { d -> d?.attachments?.filter { it.kind == AttachmentKind.PHOTO }.orEmpty() } }
        .collectAsStateWithLifecycle(initialValue = emptyList())
    if (photos.isEmpty()) {
        Box(Modifier.fillMaxSize().background(Color.Black))
        return
    }
    val pager = rememberPagerState(initialPage = startIndex.coerceIn(0, photos.lastIndex)) { photos.size }
    var chrome by remember { mutableStateOf(true) }

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { photos[it].id }) { page ->
            ZoomableImage(c.media.file(photos[page].fileName), onTap = { chrome = !chrome })
        }
        if (chrome) Row(
            Modifier.fillMaxWidth().statusBarsPadding().background(Color.Black.copy(alpha = 0.35f)).padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Color.White) }
            Text("${pager.currentPage + 1} / ${photos.size}", Modifier.weight(1f), color = Color.White)
            IconButton({
                val file = c.media.file(photos[pager.currentPage].fileName)
                val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file.copyTo(java.io.File(context.cacheDir, "exports").apply { mkdirs() }.resolve("photo.jpg"), overwrite = true))
                c.lock.expectExternalScreen()
                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null))
            }) { Icon(Icons.Filled.Share, "Share photo", tint = Color.White) }
        }
    }
}

/** A picture you can pinch to zoom and drag around; double-tap toggles zoom, single tap toggles the controls. */
@Composable
private fun ZoomableImage(file: java.io.File, onTap: () -> Unit) {
    val bmp = rememberPicture(file, 2048)
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    Box(
        Modifier.fillMaxSize()
            .pointerInput(Unit) {
                detectTapGestures(
                    onTap = { onTap() },
                    onDoubleTap = { if (scale > 1.05f) { scale = 1f; offset = Offset.Zero } else scale = 2.5f },
                )
            }
            .pointerInput(Unit) {
                // Pinch to zoom, and drag once zoomed. A one-finger drag at normal size is left alone so the pager can swipe.
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    do {
                        val event = awaitPointerEvent()
                        val handled = event.changes.any { it.isConsumed }
                        if (!handled && (event.changes.size > 1 || scale > 1.01f)) {
                            val newScale = (scale * event.calculateZoom()).coerceIn(1f, 6f)
                            offset = if (newScale <= 1.01f) Offset.Zero else offset + event.calculatePan() * newScale
                            scale = newScale
                            event.changes.forEach { if (it.positionChanged()) it.consume() }
                        }
                    } while (!handled && event.changes.any { it.pressed })
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        if (bmp != null) Image(
            bmp, null, Modifier.fillMaxSize().graphicsLayer { scaleX = scale; scaleY = scale; translationX = offset.x; translationY = offset.y },
            contentScale = ContentScale.Fit,
        )
    }
}
