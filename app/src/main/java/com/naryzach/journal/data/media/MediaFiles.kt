package com.naryzach.journal.data.media

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import kotlin.math.max

data class ImportedMedia(val fileName: String, val mime: String, val sizeBytes: Long, val width: Int, val height: Int)

/** The journal's photos and voice notes: plain files in the app's private folder, referenced from the database by file name. */
class MediaFiles(private val context: Context) {
    val dir: File = File(context.filesDir, "media").apply { mkdirs() }
    private val cameraDir: File get() = File(context.cacheDir, "camera").apply { mkdirs() }

    /** The file for [name], or null when the name could point outside the media folder (a hostile backup). */
    fun fileOrNull(name: String): File? = if (isSafeName(name)) File(dir, name) else null

    fun file(name: String): File = fileOrNull(name) ?: File(dir, "invalid")

    fun exists(name: String) = fileOrNull(name)?.exists() == true

    fun delete(name: String) { fileOrNull(name)?.delete() }

    fun newAudioFile(): File = File(dir, "${UUID.randomUUID()}.m4a")

    /** An empty file for the camera app to write into, plus the content Uri to hand it. */
    fun newCameraTarget(): Pair<File, Uri> {
        val file = File(cameraDir, "${UUID.randomUUID()}.jpg")
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        return file to uri
    }

    /**
     * Copies a picture into the journal: rotated upright, shrunk so its longest side is at most [MAX_EDGE] pixels and saved as JPEG.
     * A phone photo of 4 MB becomes ~0.4 MB, which keeps backups and the NAS copy small. Returns null if it isn't a readable picture.
     */
    suspend fun importPhoto(source: Uri): ImportedMedia? = withContext(Dispatchers.IO) {
        try {
            val resolver = context.contentResolver
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            resolver.openInputStream(source)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return@withContext null

            val orientation = resolver.openInputStream(source)?.use {
                runCatching { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
            } ?: ExifInterface.ORIENTATION_NORMAL

            var sample = 1
            while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_EDGE) sample *= 2
            val decoded = resolver.openInputStream(source)?.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            } ?: return@withContext null

            var bitmap: Bitmap = decoded
            val longest = max(bitmap.width, bitmap.height)
            if (longest > MAX_EDGE) {
                val k = MAX_EDGE.toFloat() / longest
                bitmap = Bitmap.createScaledBitmap(bitmap, (bitmap.width * k).toInt().coerceAtLeast(1), (bitmap.height * k).toInt().coerceAtLeast(1), true)
            }
            val matrix = Matrix()
            when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.postRotate(90f); matrix.postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.postRotate(270f); matrix.postScale(-1f, 1f) }
            }
            if (!matrix.isIdentity) bitmap = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)

            val name = "${UUID.randomUUID()}.jpg"
            val target = File(dir, name)
            target.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, it) }
            ImportedMedia(name, "image/jpeg", target.length(), bitmap.width, bitmap.height)
        } catch (e: Exception) {
            null
        }
    }

    /** Copies a file from a backup into the media folder under [name]. */
    fun copyIn(name: String, input: java.io.InputStream): Boolean {
        val target = fileOrNull(name) ?: return false
        target.outputStream().use { input.copyTo(it) }
        return true
    }

    /** Deletes media files nothing refers to any more (left behind by a discarded draft or an interrupted import). */
    fun sweep(known: Set<String>, olderThanMs: Long = 10 * 60_000L): Int {
        var removed = 0
        val cutoff = System.currentTimeMillis() - olderThanMs
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.name !in known && f.lastModified() < cutoff && f.delete()) removed++
        }
        cameraDir.listFiles()?.forEach { f -> if (f.lastModified() < cutoff) f.delete() }
        return removed
    }

    fun deleteAll() { dir.listFiles()?.forEach { it.delete() } }

    companion object {
        const val MAX_EDGE = 2560
        const val JPEG_QUALITY = 85
        private val SAFE = Regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,120}$")

        fun isSafeName(name: String) = SAFE.matches(name) && !name.contains("..")
    }
}
