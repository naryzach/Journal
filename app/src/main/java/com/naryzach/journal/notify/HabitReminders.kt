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
import com.naryzach.journal.core.ReminderSchedule
import com.naryzach.journal.data.HabitRepository
import com.naryzach.journal.data.db.FrequencyType
import com.naryzach.journal.data.db.HabitEntity
import com.naryzach.journal.data.db.HabitType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

class HabitReminderScheduler(
    private val context: Context,
    private val repo: HabitRepository,
) {
    private val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun pending(habitId: String): PendingIntent {
        val intent = Intent(context, HabitReminderReceiver::class.java).apply {
            action = HabitReminderReceiver.ACTION_HABIT_FIRE
            putExtra(HabitReminderReceiver.EXTRA_HABIT_ID, habitId)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode(habitId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun cancel(habitId: String) {
        alarms.cancel(pending(habitId))
    }

    fun schedule(habit: HabitEntity, now: ZonedDateTime = ZonedDateTime.now()) {
        cancel(habit.id)
        if (habit.archived) return
        val reminderTime = habit.reminderTime ?: return
        val next = nextTrigger(habit, reminderTime, now) ?: return
        val triggerMillis = next.toInstant().toEpochMilli()
        val pi = pending(habit.id)

        try {
            if (Build.VERSION.SDK_INT >= 31 && alarms.canScheduleExactAlarms()) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMillis, pi)
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMillis, pi)
            }
        } catch (_: SecurityException) {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMillis, pi)
        }
    }

    suspend fun rescheduleAll() {
        val habits = repo.getActiveHabits()
        val now = ZonedDateTime.now()
        for (h in habits) {
            if (h.reminderTime != null) {
                schedule(h, now)
            } else {
                cancel(h.id)
            }
        }
    }

    fun dismissNotification(habitId: String) {
        NotificationManagerCompat.from(context).cancel(notificationId(habitId))
    }

    /** Returns false when nothing was shown because notifications are not allowed. */
    fun postNotification(habit: HabitEntity, todayEpoch: Long = LocalDate.now().toEpochDay()): Boolean =
        postHabitNotification(context, habit, todayEpoch)

    companion object {
        const val HABIT_CHANNEL = "habit_reminders"

        fun requestCode(habitId: String): Int = (habitId.hashCode() and 0x3FFFFFFF) + 1000

        fun notificationId(habitId: String): Int = (habitId.hashCode() and 0x3FFFFFFF) + 2000

        fun ensureChannel(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(HABIT_CHANNEL) == null) {
                val channel = NotificationChannel(
                    HABIT_CHANNEL,
                    context.getString(R.string.habit_reminder_channel),
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = context.getString(R.string.habit_reminder_channel_desc)
                    enableVibration(true)
                }
                nm.createNotificationChannel(channel)
            }
        }

        fun nextTrigger(habit: HabitEntity, reminderTime: String, now: ZonedDateTime = ZonedDateTime.now()): ZonedDateTime? {
            val parts = reminderTime.split(":").mapNotNull { it.toIntOrNull() }
            if (parts.size != 2) return null
            val hour = parts[0]
            val minute = parts[1]
            if (hour !in 0..23 || minute !in 0..59) return null

            val daysMask = when (habit.frequencyType) {
                FrequencyType.SPECIFIC_DAYS -> habit.daysOfWeek
                else -> ReminderSchedule.ALL_DAYS
            }
            if (daysMask and ReminderSchedule.ALL_DAYS == 0) return null

            val schedule = ReminderSchedule(hour, minute, daysMask)
            return schedule.next(now)
        }
    }
}

/** Shows the habit's reminder. Returns false, and shows nothing, when the app isn't allowed to post notifications. */
fun postHabitNotification(context: Context, habit: HabitEntity, todayEpoch: Long): Boolean {
    if (Build.VERSION.SDK_INT >= 33 &&
        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) {
        return false
    }
    if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
    HabitReminderScheduler.ensureChannel(context)

    // Tap action: open the app to the habits screen
    val openIntent = Intent(context, MainActivity::class.java).apply {
        action = MainActivity.ACTION_OPEN_HABITS
        putExtra(MainActivity.EXTRA_HABIT_ID, habit.id)
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    }
    val openPi = PendingIntent.getActivity(
        context,
        HabitReminderScheduler.requestCode(habit.id),
        openIntent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    // "Check off" quick action button
    val notifId = HabitReminderScheduler.notificationId(habit.id)
    val checkDoneIntent = Intent(context, HabitActionReceiver::class.java).apply {
        action = HabitActionReceiver.ACTION_MARK_DONE
        putExtra(HabitActionReceiver.EXTRA_HABIT_ID, habit.id)
        putExtra(HabitActionReceiver.EXTRA_DAY_EPOCH, todayEpoch)
        putExtra(HabitActionReceiver.EXTRA_NOTIFICATION_ID, notifId)
    }
    val checkDonePi = PendingIntent.getBroadcast(
        context,
        notifId + 5000,
        checkDoneIntent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    val title = if (habit.icon.isNotBlank()) "${habit.icon}  ${habit.name}" else habit.name
    val targetValStr = if (habit.targetValue % 1.0 == 0.0) habit.targetValue.toInt().toString() else habit.targetValue.toString()
    val text = when {
        habit.description.isNotBlank() -> habit.description
        habit.journalLinked && habit.type == HabitType.NUMERIC -> "Write $targetValStr words in your journal today."
        habit.journalLinked -> "Write in your journal today."
        habit.type == HabitType.NUMERIC -> "Daily target: $targetValStr ${habit.unit}".trim()
        else -> "Time to complete your habit!"
    }

    val n = NotificationCompat.Builder(context, HabitReminderScheduler.HABIT_CHANNEL)
        .setSmallIcon(R.drawable.ic_stat_habit)
        .setContentTitle(title)
        .setContentText(text)
        .setStyle(NotificationCompat.BigTextStyle().bigText(text))
        .setContentIntent(openPi)
        .addAction(0, "Check off", checkDonePi)
        .setAutoCancel(true)
        .setPriority(NotificationCompat.PRIORITY_DEFAULT)
        .setCategory(NotificationCompat.CATEGORY_REMINDER)
        .build()

    NotificationManagerCompat.from(context).notify(notifId, n)
    return true
}

class HabitReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_HABIT_FIRE) return
        val habitId = intent.getStringExtra(EXTRA_HABIT_ID) ?: return
        val app = context.applicationContext as JournalApp
        val pendingResult = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                val habit = app.container.habits.getHabit(habitId)
                if (habit != null && !habit.archived && habit.reminderTime != null) {
                    val today = LocalDate.now(ZoneId.systemDefault()).toEpochDay()
                    val recordsToday = app.container.db.habitDao().recordsForDay(today)
                    val record = recordsToday.firstOrNull { it.habitId == habit.id }
                    val isDone = record?.completed == true || (record != null && record.value >= habit.targetValue)
                    val isScheduled = HabitRepository.isScheduledOn(habit, today)

                    if (!isDone && isScheduled) {
                        postHabitNotification(context, habit, today)
                    }
                    app.container.habitReminders.schedule(habit)
                }
            } finally {
                pendingResult.finish()
            }
        }
    }

    companion object {
        const val ACTION_HABIT_FIRE = "com.naryzach.journal.HABIT_REMINDER_FIRE"
        const val EXTRA_HABIT_ID = "extra_habit_id"
    }
}

class HabitActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_MARK_DONE) return
        val habitId = intent.getStringExtra(EXTRA_HABIT_ID) ?: return
        val dayEpoch = intent.getLongExtra(EXTRA_DAY_EPOCH, LocalDate.now().toEpochDay())
        val notifId = intent.getIntExtra(EXTRA_NOTIFICATION_ID, -1)
        if (notifId != -1) {
            NotificationManagerCompat.from(context).cancel(notifId)
        }

        val app = context.applicationContext as JournalApp
        val pendingResult = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                val habit = app.container.habits.getHabit(habitId) ?: return@launch
                app.container.habits.setHabitValue(habitId, dayEpoch, habit.targetValue)
            } finally {
                pendingResult.finish()
            }
        }
    }

    companion object {
        const val ACTION_MARK_DONE = "com.naryzach.journal.HABIT_MARK_DONE"
        const val EXTRA_HABIT_ID = "extra_habit_id"
        const val EXTRA_DAY_EPOCH = "extra_day_epoch"
        const val EXTRA_NOTIFICATION_ID = "extra_notif_id"
    }
}
