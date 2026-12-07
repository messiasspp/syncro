package com.messiasspp.syncro

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject

/**
 * Schedules, persists, and delivers advance appointment reminders via Android
 * AlarmManager so reminders survive device reboots, package updates, and time changes.
 */
object ReminderScheduler {
    private const val PREFS_NAME = "syncro_scheduled_reminders"
    private const val CHANNEL_ID = "syncro_alerts"
    private const val CHANNEL_NAME = "Syncro Reminders & Alerts"
    private const val EXTRA_NOTIFICATION_ID = "notification_id"
    private const val EXTRA_TITLE = "title"
    private const val EXTRA_BODY = "body"
    private const val KEY_TRIGGER_AT = "triggerAtMillis"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"

    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return alarmManager.canScheduleExactAlarms()
    }

    fun schedule(
        context: Context,
        id: Int,
        triggerAtMillis: Long,
        title: String,
        body: String,
    ) {
        if (triggerAtMillis <= System.currentTimeMillis()) return
        persistReminder(context, id, triggerAtMillis, title, body)
        scheduleAlarmOnly(context, id, triggerAtMillis, title, body)
    }

    private fun scheduleAlarmOnly(
        context: Context,
        id: Int,
        triggerAtMillis: Long,
        title: String,
        body: String,
    ) {
        if (triggerAtMillis <= System.currentTimeMillis()) return
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pendingIntent = buildPendingIntent(
            context = context,
            id = id,
            title = title,
            body = body,
        )
        try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
                    if (alarmManager.canScheduleExactAlarms()) {
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            triggerAtMillis,
                            pendingIntent,
                        )
                    } else {
                        alarmManager.setAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            triggerAtMillis,
                            pendingIntent,
                        )
                    }
                }
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.M -> {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                }
                else -> {
                    alarmManager.setExact(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                }
            }
        } catch (_: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            } else {
                alarmManager.set(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            }
        }
    }

    fun cancel(context: Context, id: Int) {
        removePersisted(context, id)
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pendingIntent = buildPendingIntent(
            context = context,
            id = id,
            title = "",
            body = "",
        )
        alarmManager.cancel(pendingIntent)
        pendingIntent.cancel()
    }

    fun removePersisted(context: Context, id: Int) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().remove(id.toString()).apply()
    }

    fun rescheduleAll(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val allEntries = prefs.all
        if (allEntries.isEmpty()) return

        val now = System.currentTimeMillis()
        val editor = prefs.edit()
        var mutated = false

        for ((key, rawValue) in allEntries) {
            val id = key.toIntOrNull()
            val rawJson = rawValue as? String
            if (id == null || rawJson == null) {
                editor.remove(key)
                mutated = true
                continue
            }

            try {
                val obj = JSONObject(rawJson)
                val triggerAtMillis = obj.optLong(KEY_TRIGGER_AT, 0L)
                val title = obj.optString(KEY_TITLE, "Syncro Reminder")
                val body = obj.optString(KEY_BODY, "Upcoming scheduled event.")
                if (triggerAtMillis <= now) {
                    editor.remove(key)
                    mutated = true
                } else {
                    scheduleAlarmOnly(context, id, triggerAtMillis, title, body)
                }
            } catch (_: Exception) {
                editor.remove(key)
                mutated = true
            }
        }

        if (mutated) {
            editor.apply()
        }
    }

    private fun persistReminder(
        context: Context,
        id: Int,
        triggerAtMillis: Long,
        title: String,
        body: String,
    ) {
        val json = JSONObject().apply {
            put(KEY_TRIGGER_AT, triggerAtMillis)
            put(KEY_TITLE, title)
            put(KEY_BODY, body)
        }.toString()
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(id.toString(), json)
            .apply()
    }

    fun showNotification(
        context: Context,
        id: Int,
        title: String,
        body: String,
    ) {
        val manager = context.getSystemService(
            Context.NOTIFICATION_SERVICE,
        ) as? NotificationManager ?: return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH,
            )
            manager.createNotificationChannel(channel)
        }

        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
        val contentFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentPendingIntent = launchIntent?.let {
            PendingIntent.getActivity(context, id, it, contentFlags)
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)

        if (contentPendingIntent != null) {
            builder.setContentIntent(contentPendingIntent)
        }

        try {
            manager.notify(id, builder.build())
        } catch (_: SecurityException) {
            // Ignored when POST_NOTIFICATIONS runtime permission is denied.
        }
    }

    private fun buildPendingIntent(
        context: Context,
        id: Int,
        title: String,
        body: String,
    ): PendingIntent {
        val intent = Intent(context, ReminderReceiver::class.java).apply {
            putExtra(EXTRA_NOTIFICATION_ID, id)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_BODY, body)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getBroadcast(context, id, intent, flags)
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("notification_id", 301)
        val title = intent.getStringExtra("title") ?: "Syncro Reminder"
        val body = intent.getStringExtra("body") ?: "Upcoming scheduled event."
        ReminderScheduler.removePersisted(context, id)
        ReminderScheduler.showNotification(context, id, title, body)
    }
}

class ReminderBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        ReminderScheduler.rescheduleAll(context)
    }
}
