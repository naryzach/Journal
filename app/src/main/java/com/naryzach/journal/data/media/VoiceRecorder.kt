package com.naryzach.journal.data.media

import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import java.io.File

data class Recording(val file: File, val durationMs: Long)

/** Records a voice note to an AAC (.m4a) file in the media folder: about half a megabyte per minute. */
class VoiceRecorder(private val context: Context, private val media: MediaFiles) {
    private var recorder: MediaRecorder? = null
    private var file: File? = null
    private var startedAt = 0L

    val isRecording get() = recorder != null

    fun start(): Boolean {
        if (recorder != null) return true
        val target = media.newAudioFile()
        val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else @Suppress("DEPRECATION") MediaRecorder()
        return try {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioEncodingBitRate(64_000)
            r.setAudioSamplingRate(44_100)
            r.setAudioChannels(1)
            r.setOutputFile(target.absolutePath)
            r.prepare()
            r.start()
            recorder = r; file = target; startedAt = SystemClock.elapsedRealtime()
            true
        } catch (e: Exception) {
            runCatching { r.release() }
            target.delete()
            false
        }
    }

    /** Stops and keeps the recording, or returns null if it was too short or failed. */
    fun stop(): Recording? {
        val r = recorder ?: return null
        val f = file
        val duration = SystemClock.elapsedRealtime() - startedAt
        recorder = null; file = null
        return try {
            r.stop()
            r.release()
            if (f != null && duration >= 800) Recording(f, duration) else { f?.delete(); null }
        } catch (e: Exception) { // "stop failed": nothing usable was recorded
            runCatching { r.release() }
            f?.delete()
            null
        }
    }

    fun cancel() {
        val r = recorder ?: return
        recorder = null
        runCatching { r.stop() }
        runCatching { r.release() }
        file?.delete()
        file = null
    }
}
