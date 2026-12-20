package com.vectevo.deep_sky.platform.reminders

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.vectevo.deep_sky.MainActivity
import com.vectevo.deep_sky.R
import com.vectevo.deep_sky.platform.push.DeepSkyFirebaseMessagingService
import com.vectevo.deep_sky.platform.push.RuntimeFirebaseCoordinator

/**
 * Posts a strictly generic, localized on-device Countdown reminder notification when an
 * [android.app.AlarmManager] alarm fires (`S5-AND-01`, `F-16`, `S-02`, `N-07`).
 */
class CountdownReminderReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "CountdownReminderRx"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != CountdownReminderCoordinator.ACTION_COUNTDOWN_REMINDER) {
            return
        }
        val reminderId = intent.getStringExtra(CountdownReminderCoordinator.EXTRA_REMINDER_ID)?.trim().orEmpty()
        val kind = intent.getStringExtra(CountdownReminderCoordinator.EXTRA_REMINDER_KIND)?.trim().orEmpty()
        if (reminderId.isNotEmpty()) {
            CountdownReminderCoordinator(context).removeFiredReminder(reminderId)
        }

        val pushCoordinator = RuntimeFirebaseCoordinator(context)
        pushCoordinator.ensureNotificationChannel()
        if (!pushCoordinator.hasNotificationPermission()) {
            Log.d(TAG, "POST_NOTIFICATIONS not granted; skipping countdown reminder.")
            return
        }

        val bodyResId = when (kind) {
            CountdownReminderCoordinator.KIND_DAY_BEFORE -> R.string.countdown_reminder_day_before
            CountdownReminderCoordinator.KIND_EVENT_TIME -> R.string.countdown_reminder_event_time
            else -> R.string.countdown_reminder_event_time
        }

        val localizedCtx = pushCoordinator.localizedContext()
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            action = DeepSkyFirebaseMessagingService.ACTION_NOTIFICATION_TAP
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(DeepSkyFirebaseMessagingService.EXTRA_NOTIFICATION_ROUTE, "home")
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            4200 + (reminderId.hashCode() and 0x3FF),
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val isQuiet = pushCoordinator.isQuietHoursActiveNow()
        val builder = NotificationCompat.Builder(context, RuntimeFirebaseCoordinator.GENTLE_GESTURES_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setContentTitle(localizedCtx.getString(R.string.push_title_generic))
            .setContentText(localizedCtx.getString(bodyResId))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setSilent(isQuiet)
            .setAutoCancel(true)
            .setContentIntent(contentIntent)

        if (!isQuiet) {
            builder.setVibrate(longArrayOf(0L, 70L, 90L, 50L))
        }

        val notificationId = 4200 + (reminderId.hashCode() and 0x3FF)
        try {
            NotificationManagerCompat.from(context).notify(notificationId, builder.build())
        } catch (sec: SecurityException) {
            Log.w(TAG, "Missing notification permission when posting countdown reminder", sec)
        }
    }
}
