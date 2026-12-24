package com.naryzach.journal.notify

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import androidx.core.app.NotificationCompat
import com.naryzach.journal.R

/** Shown while a backup started by hand is running. Android lets the app keep its connections for it when it is no longer on the screen. */
object BackupNotification {
    const val ID = 42
    private const val CHANNEL = "backup"

    fun build(context: Context): Notification {
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(
            NotificationChannel(CHANNEL, context.getString(R.string.backup_channel), NotificationManager.IMPORTANCE_LOW).apply {
                description = context.getString(R.string.backup_channel_desc)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
            }
        )
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.let { PendingIntent.getActivity(context, 2, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE) }
        return NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_journal)
            .setContentTitle("Backing up")
            .setProgress(0, 0, true)
            .setOngoing(true)
            .setContentIntent(open)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setVisibility(NotificationCompat.VISIBILITY_SECRET) // the lock screen shows nothing about a journal
            .build()
    }
}
