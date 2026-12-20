package com.vectevo.deep_sky.platform.push

import android.app.PendingIntent
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.vectevo.deep_sky.MainActivity
import com.vectevo.deep_sky.R
import com.vectevo.deep_sky.platform.PlatformBridgePlugin
import com.vectevo.deep_sky.platform.widget.BackgroundWidgetSyncWorker
import com.vectevo.deep_sky.platform.widget.HomeWidgetCoordinator

/**
 * Handles background data-only FCM wakeup messages and token rotation (`SP-01`, `S-02`, `S3-AND-01`).
 *
 * Notice that [com.vectevo.deep_sky.DeepSkyApplication.onCreate] always runs first to initialize FirebaseApp from
 * runtime preferences when Android cold-starts this service after task dismissal or boot.
 */
class DeepSkyFirebaseMessagingService : FirebaseMessagingService() {

    companion object {
        private const val TAG = "DeepSkyFcmService"
        private const val WAKEUP_NOTIFICATION_ID = 4101
        const val ACTION_NOTIFICATION_TAP = "com.vectevo.deep_sky.action.NOTIFICATION_TAP"
        const val EXTRA_NOTIFICATION_ROUTE = "deep_sky_notification_route"
        const val EXTRA_NOTIFICATION_L10N_KEY = "deep_sky_notification_l10n_key"
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        Log.i(TAG, "Received rotated FCM token (len=${token.length})")
        RuntimeFirebaseCoordinator(applicationContext).savePendingToken(token)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        val coordinator = RuntimeFirebaseCoordinator(applicationContext)
        coordinator.ensureNotificationChannel()

        // Privacy rule S-02: ignore any unexpected display fields and resolve purely from l10nKey.
        val key = message.data["l10nKey"] ?: "wakeup.generic"
        coordinator.recordWakeup(key, System.currentTimeMillis())
        // AU-18 / ADR-0015: If the Flutter engine is currently attached, wake Dart directly.
        // Otherwise, if any Countdown widget or lock-screen wallpaper is active, enqueue
        // expedited WorkManager headless E2EE sync (`S5b-AND-02`).
        val handledInForeground = PlatformBridgePlugin.dispatchForegroundWakeup(key)
        if (!handledInForeground && HomeWidgetCoordinator(applicationContext).needsBackgroundRefresh()) {
            BackgroundWidgetSyncWorker.enqueue(applicationContext)
        }

        val bodyResId = when (key) {
            "wakeup.thinking_of_you" -> R.string.push_body_thinking_of_you
            "wakeup.new_moment" -> R.string.push_body_new_moment
            "wakeup.capsule_ready" -> R.string.push_body_capsule_ready
            "wakeup.daily_prompt" -> R.string.push_body_daily_prompt
            "wakeup.pairing_request" -> R.string.push_body_pairing_request
            else -> R.string.push_body_generic
        }

        if (!coordinator.hasNotificationPermission()) {
            Log.w(TAG, "POST_NOTIFICATIONS not granted; wakeup recorded but notification skipped.")
            return
        }

        val localizedCtx = coordinator.localizedContext()
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = ACTION_NOTIFICATION_TAP
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_NOTIFICATION_ROUTE, "home")
            putExtra(EXTRA_NOTIFICATION_L10N_KEY, key)
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val isQuiet = coordinator.isQuietHoursActiveNow()
        val builder = NotificationCompat.Builder(this, RuntimeFirebaseCoordinator.GENTLE_GESTURES_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ContextCompat.getColor(this, R.color.notification_accent))
            .setContentTitle(localizedCtx.getString(R.string.push_title_generic))
            .setContentText(localizedCtx.getString(bodyResId))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setSilent(isQuiet)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)

        if (!isQuiet) {
            builder.setVibrate(longArrayOf(0L, 70L, 90L, 50L))
        }

        try {
            NotificationManagerCompat.from(this).notify(WAKEUP_NOTIFICATION_ID, builder.build())
        } catch (sec: SecurityException) {
            Log.w(TAG, "Missing notification permission when posting wakeup", sec)
        }
    }
}
