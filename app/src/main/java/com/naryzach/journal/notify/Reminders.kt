package com.naryzach.journal.notify

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.naryzach.journal.JournalApp
import com.naryzach.journal.MainActivity
import com.naryzach.journal.R
import com.naryzach.journal.core.Prompts
import com.naryzach.journal.data.settings.AppSettings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

/** Schedules one inexact alarm for the next reminder; each firing schedules the one after. */
class ReminderScheduler(context: Context) {
    private val app = context.applicationContext
    private val alarms = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun pending(): PendingIntent = PendingIntent.getBroadcast(
        app, 0, Intent(app, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_FIRE),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun apply(settings: AppSettings, now: ZonedDateTime = ZonedDateTime.now()) {
        alarms.cancel(pending())
        if (!settings.reminderEnabled) return
        val next = settings.reminder.next(now) ?: return
        // not exact: the reminder may arrive a few minutes late in Doze, which is fine for a nudge to write
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.toInstant().toEpochMilli(), pending())
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext as JournalApp
        val pendingResult = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                val settings = app.container.settings.current()
                if (intent.action == ACTION_FIRE && settings.reminderEnabled) {
                    val today = LocalDate.now(ZoneId.systemDefault()).toEpochDay()
                    val wrote = settings.reminderSkipIfWritten && app.container.repo.countOnDay(today) > 0
                    if (!wrote) post(context)
                }
                app.container.reminders.apply(settings)
            } finally {
                pendingResult.finish()
            }
        }
    }

    private fun post(context: Context) {
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        ensureChannel(context)
        val open = PendingIntent.getActivity(
            context, 1, Intent(context, MainActivity::class.java).setAction(MainActivity.ACTION_NEW_ENTRY).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val prompt = Prompts.forDay(LocalDate.now().toEpochDay())
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_journal)
            .setContentTitle("Time to write")
            .setContentText(prompt)
            .setStyle(NotificationCompat.BigTextStyle().bigText(prompt))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_SECRET) // the lock screen shows nothing about a journal
            .build()
        NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, n)
    }

    companion object {
        const val ACTION_FIRE = "com.naryzach.journal.REMINDER_FIRE"
        const val CHANNEL = "writing_reminder"
        private const val NOTIFICATION_ID = 41

        fun ensureChannel(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(CHANNEL, context.getString(R.string.reminder_channel), NotificationManager.IMPORTANCE_DEFAULT).apply {
                        description = context.getString(R.string.reminder_channel_desc)
                        lockscreenVisibility = android.app.Notification.VISIBILITY_SECRET
                    }
                )
            }
        }
    }
}

/** Re-arms both writing prompts and habit reminders after a reboot, app update, or clock change. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // The receiver has to be exported to hear the system, which also lets any app send it an intent: only the real broadcasts count.
        if (intent.action !in SYSTEM_ACTIONS) return
        val app = context.applicationContext as? JournalApp ?: return
        val pendingResult = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                val s = app.container.settings.current()
                app.container.reminders.apply(s)
                app.container.habitReminders.rescheduleAll()
            } finally {
                pendingResult.finish()
            }
        }
    }

    private companion object {
        /** The same four actions the manifest registers this receiver for. */
        val SYSTEM_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
        )
    }
}

