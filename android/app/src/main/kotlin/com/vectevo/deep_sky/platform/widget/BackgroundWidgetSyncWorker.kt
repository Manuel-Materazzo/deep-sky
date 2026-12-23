package com.vectevo.deep_sky.platform.widget

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.vectevo.deep_sky.R
import com.vectevo.deep_sky.platform.PlatformBridgePlugin
import com.vectevo.deep_sky.platform.push.RuntimeFirebaseCoordinator
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * Push-triggered WorkManager worker that spins up a bounded, single-flight headless
 * Flutter isolate (`deepSkyBackgroundSyncMain`) to sync E2EE events, refresh reminders,
 * update Countdown widgets, and recompose opted-in `FLAG_LOCK` wallpaper (`S5b-AND-02`,
 * `ADR-0015`, `S-01`, `S-07`).
 */
class BackgroundWidgetSyncWorker(
    appContext: Context,
    workerParams: WorkerParameters,
) : Worker(appContext, workerParams) {

    companion object {
        private const val TAG = "BgWidgetSyncWorker"
        private const val UNIQUE_WORK_NAME = "deep_sky_widget_bg_sync"
        private const val BG_SYNC_CHANNEL = "com.vectevo.deep_sky/background_sync"
        private const val DART_ENTRYPOINT = "deepSkyBackgroundSyncMain"
        private const val TIMEOUT_SECONDS = 25L
        private const val MAX_RETRY_ATTEMPTS = 2
        private const val FG_NOTIFICATION_ID = 4109

        private val inFlight = AtomicBoolean(false)

        fun enqueue(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val request = OneTimeWorkRequestBuilder<BackgroundWidgetSyncWorker>()
                .setConstraints(constraints)
                .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                .build()
            // APPEND_OR_REPLACE avoids cancelling an active worker whose thread still holds
            // the single-flight lock, ensuring burst wakeups are processed sequentially (R5b-07).
            WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(
                UNIQUE_WORK_NAME,
                ExistingWorkPolicy.APPEND_OR_REPLACE,
                request,
            )
        }

        /**
         * Cancels queued/active background sync work when the foreground Flutter engine attaches
         * so both isolates do not race on encrypted cache or key writes (`R5b-04`).
         */
        fun cancel(context: Context) {
            WorkManager.getInstance(context.applicationContext).cancelUniqueWork(UNIQUE_WORK_NAME)
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val engineRef = AtomicReference<FlutterEngine?>(null)
    private val bridgeRef = AtomicReference<PlatformBridgePlugin?>(null)
    private val syncChannelRef = AtomicReference<MethodChannel?>(null)
    private val teardownStarted = AtomicBoolean(false)

    private fun teardownEngine() {
        if (!teardownStarted.compareAndSet(false, true)) {
            return
        }
        val teardownLatch = CountDownLatch(1)
        mainHandler.post {
            try {
                syncChannelRef.getAndSet(null)?.setMethodCallHandler(null)
                bridgeRef.getAndSet(null)?.detach()
                engineRef.getAndSet(null)?.destroy()
            } catch (_: Throwable) {
                // Best-effort engine teardown.
            } finally {
                teardownLatch.countDown()
            }
        }
        runCatching { teardownLatch.await(5, TimeUnit.SECONDS) }
    }

    override fun onStopped() {
        teardownEngine()
        super.onStopped()
    }

    override fun getForegroundInfo(): ForegroundInfo {
        val pushCoord = RuntimeFirebaseCoordinator(applicationContext)
        pushCoord.ensureNotificationChannel()
        val locCtx = pushCoord.localizedContext()
        val notification = NotificationCompat.Builder(
            applicationContext,
            RuntimeFirebaseCoordinator.GENTLE_GESTURES_CHANNEL_ID,
        )
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ContextCompat.getColor(applicationContext, R.color.notification_accent))
            .setContentTitle(locCtx.getString(R.string.push_title_generic))
            .setContentText(locCtx.getString(R.string.widget_bg_sync_notification))
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setSilent(true)
            .setOngoing(true)
            .build()
        return ForegroundInfo(FG_NOTIFICATION_ID, notification)
    }

    override fun doWork(): Result {
        if (PlatformBridgePlugin.isForegroundEngineAttached()) {
            Log.i(TAG, "Foreground engine already attached; skipping background sync.")
            return Result.success()
        }
        if (!HomeWidgetCoordinator(applicationContext).needsBackgroundRefresh()) {
            Log.i(TAG, "No active widgets or lock-screen wallpaper; skipping background sync.")
            return Result.success()
        }
        if (!inFlight.compareAndSet(false, true)) {
            Log.i(TAG, "Background sync already in flight; retrying shortly.")
            return if (runAttemptCount < MAX_RETRY_ATTEMPTS) Result.retry() else Result.success()
        }

        teardownStarted.set(false)
        val doneLatch = CountDownLatch(1)
        val successRef = AtomicBoolean(false)

        try {
            val loader = FlutterInjector.instance().flutterLoader()
            val initLatch = CountDownLatch(1)
            val initError = AtomicReference<Throwable?>(null)
            mainHandler.post {
                try {
                    if (!loader.initialized()) {
                        loader.startInitialization(applicationContext)
                    }
                    loader.ensureInitializationComplete(applicationContext, null)

                    val engine = FlutterEngine(applicationContext)
                    GeneratedPluginRegistrant.registerWith(engine)
                    val bridge = PlatformBridgePlugin(
                        context = applicationContext,
                        activity = null,
                        isForeground = false,
                    ).also { it.register(engine) }

                    val bgChannel = MethodChannel(
                        engine.dartExecutor.binaryMessenger,
                        BG_SYNC_CHANNEL,
                    )
                    bgChannel.setMethodCallHandler { call, result ->
                        if (call.method == "complete") {
                            val ok = call.argument<Boolean>("ok") ?: false
                            successRef.set(ok)
                            result.success(null)
                            doneLatch.countDown()
                        } else {
                            result.notImplemented()
                        }
                    }

                    engineRef.set(engine)
                    bridgeRef.set(bridge)
                    syncChannelRef.set(bgChannel)

                    val entrypoint = DartExecutor.DartEntrypoint(
                        loader.findAppBundlePath(),
                        DART_ENTRYPOINT,
                    )
                    engine.dartExecutor.executeDartEntrypoint(entrypoint)
                } catch (t: Throwable) {
                    initError.set(t)
                    doneLatch.countDown()
                } finally {
                    initLatch.countDown()
                }
            }

            initLatch.await(10, TimeUnit.SECONDS)
            if (initError.get() != null) {
                Log.w(TAG, "Failed to start headless Flutter engine for background sync.")
                return Result.retry()
            }

            val completedInTime = doneLatch.await(TIMEOUT_SECONDS, TimeUnit.SECONDS)
            if (!completedInTime) {
                Log.w(TAG, "Headless background sync timed out after ${TIMEOUT_SECONDS}s.")
                return if (runAttemptCount < MAX_RETRY_ATTEMPTS) Result.retry() else Result.failure()
            }
            if (successRef.get()) {
                return Result.success()
            }
            return if (runAttemptCount < MAX_RETRY_ATTEMPTS) Result.retry() else Result.failure()
        } catch (t: Throwable) {
            Log.w(TAG, "Background widget sync failed cleanly.", t)
            return if (runAttemptCount < MAX_RETRY_ATTEMPTS) Result.retry() else Result.failure()
        } finally {
            teardownEngine()
            inFlight.set(false)
        }
    }
}
