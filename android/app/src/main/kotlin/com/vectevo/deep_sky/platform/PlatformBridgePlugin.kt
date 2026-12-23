package com.vectevo.deep_sky.platform

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.os.Build
import java.io.File
import java.lang.ref.WeakReference
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import android.provider.MediaStore
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import com.vectevo.deep_sky.platform.installer.ApkInstallerCoordinator
import com.vectevo.deep_sky.platform.media.CountdownPhotoProcessor
import com.vectevo.deep_sky.platform.push.DeepSkyFirebaseMessagingService
import com.vectevo.deep_sky.platform.push.RuntimeFirebaseCoordinator
import com.vectevo.deep_sky.platform.reminders.CountdownReminderCoordinator
import com.vectevo.deep_sky.platform.scanner.QrScannerActivity
import com.vectevo.deep_sky.platform.widget.BackgroundWidgetSyncWorker
import com.vectevo.deep_sky.platform.widget.CountdownWidgetProvider
import com.vectevo.deep_sky.platform.widget.HomeWidgetCoordinator
import com.vectevo.deep_sky.platform.widget.LockScreenLayoutCalculator
import com.vectevo.deep_sky.platform.widget.LockScreenWallpaperCoordinator
import com.vectevo.deep_sky.platform.widget.WidgetProjection
import java.util.concurrent.Executors
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Unified native Android bridge exposed to Flutter over [CHANNEL_NAME] (APP-02).
 * Hosts coordinators for APK installation (SP-03/F-19), runtime FCM (SP-01/TC-04),
 * and home screen widgets (F-13).
 */
class PlatformBridgePlugin(
    private val context: Context,
    private val activity: Activity? = null,
    private val isForeground: Boolean = true,
    private val installerCoordinator: ApkInstallerCoordinator = ApkInstallerCoordinator(context),
    private val widgetCoordinator: HomeWidgetCoordinator = HomeWidgetCoordinator(context),
    private val pushCoordinator: RuntimeFirebaseCoordinator = RuntimeFirebaseCoordinator(context),
    private val reminderCoordinator: CountdownReminderCoordinator = CountdownReminderCoordinator(context),
    private val lockScreenCoordinator: LockScreenWallpaperCoordinator = LockScreenWallpaperCoordinator(context),
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.vectevo.deep_sky/platform"
        private const val REQ_POST_NOTIFICATIONS = 4102
        private const val REQ_SCAN_QR = 4104
        private const val REQ_PICK_COUNTDOWN_PHOTO = 4105
        private const val REQ_PICK_DRAWING_PHOTO = 4107
        private const val REQ_PICK_LOCK_BASE_PHOTO = 4106

        @Volatile
        private var activePluginRef: WeakReference<PlatformBridgePlugin>? = null

        @Volatile
        private var secureScreenEnabled: Boolean = false

        fun isForegroundEngineAttached(): Boolean = activePluginRef?.get() != null

        /**
         * Re-applies the native `FLAG_SECURE` window state after an Activity recreation
         * around a retained `FlutterEngine` (`R5b-03`, `AU-24`).
         */
        fun applySecureScreen(activity: Activity) {
            val enabled = secureScreenEnabled
            activity.runOnUiThread {
                if (enabled) {
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
            }
        }

        /**
         * Forwards a foreground FCM data-only wakeup to the attached Flutter engine (`AU-18`).
         * Returns `true` when a foreground engine was attached to handle it immediately.
         */
        fun dispatchForegroundWakeup(l10nKey: String): Boolean {
            val plugin = activePluginRef?.get() ?: return false
            plugin.notifyForegroundWakeup(l10nKey)
            return true
        }
    }

    private var methodChannel: MethodChannel? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingPickPhotoResult: MethodChannel.Result? = null
    private var pendingPickDrawingPhotoResult: MethodChannel.Result? = null
    private var pendingPickLockBasePhotoResult: MethodChannel.Result? = null
    private var pendingDeepLink: String? = null
    private var pendingNotificationRoute: String? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var pendingClipboardClear: Runnable? = null
    private var clipboardClearDeadlineElapsedMs: Long = 0L
    private var lastSensitiveCopiedText: String? = null

    fun register(flutterEngine: FlutterEngine) {
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
        if (isForeground) {
            activePluginRef = WeakReference(this)
            // Cancel any queued headless background sync when the foreground engine attaches
            // so both isolates do not race on encrypted cache/key writes (R5b-04).
            runCatching { BackgroundWidgetSyncWorker.cancel(context) }
        }
    }

    fun detach() {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        if (isForeground && activePluginRef?.get() === this) {
            activePluginRef = null
        }
    }

    private fun notifyForegroundWakeup(l10nKey: String) {
        mainHandler.post {
            methodChannel?.invokeMethod("onPushWakeup", l10nKey)
        }
    }

    fun handleIntent(intent: Intent?) {
        // R34-I3: MainActivity is exported, so honor the route extra only for Deep Sky's own
        // notification-tap or widget-tap PendingIntents.
        val notificationRoute = if (
            intent?.action == DeepSkyFirebaseMessagingService.ACTION_NOTIFICATION_TAP ||
            intent?.action == CountdownWidgetProvider.ACTION_WIDGET_TAP
        ) {
            intent
                .getStringExtra(DeepSkyFirebaseMessagingService.EXTRA_NOTIFICATION_ROUTE)
                ?.trim()
        } else {
            null
        }
        if (!notificationRoute.isNullOrEmpty()) {
            pendingNotificationRoute = notificationRoute
            mainHandler.post {
                methodChannel?.invokeMethod("onNotificationTap", notificationRoute)
            }
            return
        }
        if (intent?.action != Intent.ACTION_VIEW) {
            return
        }
        val data = intent.data ?: return
        val scheme = data.scheme?.lowercase() ?: return
        val isInviteUri = (scheme == "https" && (data.path?.startsWith("/join") == true)) ||
            (scheme == "deepsky" && data.host == "pair")
        if (!isInviteUri) {
            return
        }
        val uriString = data.toString()
        pendingDeepLink = uriString
        methodChannel?.invokeMethod("onDeepLink", uriString)
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQ_POST_NOTIFICATIONS) {
            return false
        }
        val granted = (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) &&
            pushCoordinator.hasNotificationPermission()
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ping" -> result.success("pong")
            "getPlatformCapabilities" -> result.success(buildCapabilitiesMap())
            "canRequestPackageInstalls" -> result.success(installerCoordinator.canRequestPackageInstalls())
            "openInstallPermissionSettings" -> {
                installerCoordinator.openInstallUnknownAppsSettings()
                result.success(null)
            }
            "getUpdateStorageInfo" -> result.success(
                mapOf(
                    "stagingDir" to installerCoordinator.getStagingDirectory().absolutePath,
                    "availableBytes" to installerCoordinator.getAvailableStorageBytes(),
                ),
            )
            "installVerifiedApk" -> {
                val path = call.argument<String>("apkPath").orEmpty()
                ioExecutor.execute {
                    val outcome = installerCoordinator.installVerifiedApk(path)
                    mainHandler.post {
                        outcome
                            .onSuccess { status -> result.success(status) }
                            .onFailure { err ->
                                val msg = err.message ?: "unknown_error:Failed to install APK."
                                val splitIdx = msg.indexOf(':')
                                val code = if (splitIdx > 0) msg.substring(0, splitIdx) else "install_failed"
                                val detail = if (splitIdx > 0) msg.substring(splitIdx + 1) else msg
                                result.error(code, detail, null)
                            }
                    }
                }
            }
            "configureRuntimePush" -> handleConfigurePush(call, result)
            "getPushStatus" -> result.success(pushCoordinator.statusMap())
            "consumePendingPushToken" -> result.success(pushCoordinator.consumePendingToken() ?: "")
            "clearRuntimePushConfig" -> {
                pushCoordinator.clearStoredConfig()
                result.success(null)
            }
            "requestNotificationPermission" -> handleRequestNotificationPermission(result)
            "openNotificationSettings" -> result.success(pushCoordinator.openNotificationSettings(activity))
            "shareText" -> handleShareText(call, result)
            "scanQrCode" -> handleScanQrCode(call, result)
            "consumePendingDeepLink" -> {
                val uri = pendingDeepLink
                pendingDeepLink = null
                result.success(uri ?: "")
            }
            "consumePendingNotificationRoute" -> {
                val route = pendingNotificationRoute
                pendingNotificationRoute = null
                result.success(route ?: "")
            }
            "setQuietHours" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                val startMinutes = call.argument<Int>("startMinutes")
                    ?: RuntimeFirebaseCoordinator.DEFAULT_QUIET_START_MINUTES
                val endMinutes = call.argument<Int>("endMinutes")
                    ?: RuntimeFirebaseCoordinator.DEFAULT_QUIET_END_MINUTES
                pushCoordinator.setQuietHours(enabled, startMinutes, endMinutes)
                result.success(null)
            }
            "getQuietHours" -> result.success(pushCoordinator.getQuietHours())
            "setNotificationLanguage" -> {
                val languageCode = call.argument<String>("languageCode")
                pushCoordinator.setNotificationLanguage(languageCode)
                result.success(null)
            }
            "setSecureScreen" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                secureScreenEnabled = enabled
                activity?.let { applySecureScreen(it) }
                result.success(null)
            }
            "copySensitiveText" -> {
                val text = call.argument<String>("text").orEmpty()
                val clearAfterSeconds = (call.argument<Int>("clearAfterSeconds") ?: 45).coerceIn(5, 300)
                copySensitiveToClipboard(text, clearAfterSeconds)
                result.success(true)
            }
            "isConnectionUnmetered" -> {
                val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                val unmetered = cm?.isActiveNetworkMetered == false
                result.success(unmetered)
            }
            "getContentPackRootDir" -> {
                val dir = File(context.filesDir, "content_packs")
                if (!dir.exists()) {
                    dir.mkdirs()
                }
                result.success(dir.absolutePath)
            }
            "getOfflineCacheRootDir" -> {
                val dir = File(context.filesDir, "offline_cache")
                if (!dir.exists()) {
                    dir.mkdirs()
                }
                result.success(dir.absolutePath)
            }
            "getBlobCacheRootDir" -> {
                val dir = File(context.cacheDir, "deep_sky_blobs")
                if (!dir.exists()) {
                    dir.mkdirs()
                }
                result.success(dir.absolutePath)
            }
            "pickCountdownCoverPhoto" -> handlePickCountdownCoverPhoto(result)
            "pickDrawingPhotoSticker" -> handlePickDrawingPhotoSticker(result)
            "requestPinDrawingWidget" -> {
                val variant = call.argument<String>("variant") ?: HomeWidgetCoordinator.WIDGET_VARIANT_CARD
                result.success(widgetCoordinator.requestPinDrawingWidget(variant))
            }
            "syncCountdownReminders" -> handleSyncCountdownReminders(call, result)
            "clearCountdownReminders" -> {
                reminderCoordinator.cancelAll()
                result.success(null)
            }
            "syncWidgetSnapshot" -> handleSyncWidgetSnapshot(call, result)
            "clearWidgetData" -> {
                ioExecutor.execute {
                    widgetCoordinator.clearAll()
                    mainHandler.post { result.success(null) }
                }
            }
            "requestPinCountdownWidget" -> {
                val variant = call.argument<String>("variant") ?: HomeWidgetCoordinator.WIDGET_VARIANT_CARD
                result.success(widgetCoordinator.requestPinCountdownWidget(variant))
            }
            "getWidgetCapabilities" -> result.success(widgetCoordinator.getCapabilitiesMap())
            "pickLockScreenBasePhoto" -> handlePickLockScreenBasePhoto(result)
            "loadLockScreenBasePhotoPreview" -> handleLoadLockScreenBasePhotoPreview(result)
            "applyLockScreenWallpaper" -> handleApplyLockScreenWallpaper(call, result)
            "clearLockScreenWallpaper" -> handleClearLockScreenWallpaper(call, result)
            else -> result.notImplemented()
        }
    }

    fun onResume() {
        val deadline = clipboardClearDeadlineElapsedMs
        if (deadline > 0L && SystemClock.elapsedRealtime() >= deadline) {
            clearSensitiveClipboard(forceClearOnApi28Plus = false)
        }
    }

    private fun copySensitiveToClipboard(text: String, clearAfterSeconds: Int) {
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newPlainText("Deep Sky", text)
        val extraKey = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ClipDescription.EXTRA_IS_SENSITIVE
        } else {
            "android.content.extra.IS_SENSITIVE"
        }
        clip.description.extras = PersistableBundle().apply {
            putBoolean(extraKey, true)
        }
        clipboard.setPrimaryClip(clip)

        pendingClipboardClear?.let { mainHandler.removeCallbacks(it) }
        lastSensitiveCopiedText = text
        clipboardClearDeadlineElapsedMs = SystemClock.elapsedRealtime() + clearAfterSeconds * 1000L
        val clearTask = Runnable {
            // AU-08: On Android 10+, background apps cannot read primaryClip (returns null).
            // Clear unconditionally on API 28+ when the timer fires so Recovery Keys and invite
            // links do not remain on the clipboard after switching to a messenger.
            clearSensitiveClipboard(forceClearOnApi28Plus = true)
        }
        pendingClipboardClear = clearTask
        mainHandler.postDelayed(clearTask, clearAfterSeconds * 1000L)
    }

    private fun clearSensitiveClipboard(forceClearOnApi28Plus: Boolean) {
        pendingClipboardClear?.let { mainHandler.removeCallbacks(it) }
        pendingClipboardClear = null
        val expectedText = lastSensitiveCopiedText
        clipboardClearDeadlineElapsedMs = 0L
        lastSensitiveCopiedText = null

        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && forceClearOnApi28Plus) {
            clipboard.clearPrimaryClip()
            return
        }
        val current = clipboard.primaryClip
            ?.takeIf { it.itemCount > 0 }
            ?.getItemAt(0)
            ?.text
            ?.toString()
        if (current == null || current == expectedText) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                clipboard.clearPrimaryClip()
            } else {
                clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
            }
        }
    }

    private fun handleConfigurePush(call: MethodCall, result: MethodChannel.Result) {
        val projectId = call.argument<String>("projectId")?.trim().orEmpty()
        val apiKey = call.argument<String>("apiKey")?.trim().orEmpty()
        val appId = call.argument<String>("appId")?.trim().orEmpty()
        val senderId = call.argument<String>("senderId")?.trim().orEmpty()

        val config = RuntimeFirebaseCoordinator.RuntimeConfig(
            projectId = projectId,
            apiKey = apiKey,
            appId = appId,
            senderId = senderId,
        )

        pushCoordinator.configureAndFetchToken(
            config = config,
            onSuccess = { token -> result.success(token) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleRequestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(pushCoordinator.hasNotificationPermission())
            return
        }
        val runtimeGranted = androidx.core.content.ContextCompat.checkSelfPermission(
            context,
            android.Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (runtimeGranted) {
            result.success(pushCoordinator.hasNotificationPermission())
            return
        }
        val hostActivity = activity
        if (hostActivity == null) {
            result.success(false)
            return
        }
        pendingPermissionResult?.error("cancelled", "Superseded by a new permission request.", null)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            hostActivity,
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS,
        )
    }

    private fun handleShareText(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")?.trim().orEmpty()
        val subject = call.argument<String>("subject")?.trim()
        if (text.isEmpty()) {
            result.success(false)
            return
        }
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            if (!subject.isNullOrEmpty()) {
                putExtra(Intent.EXTRA_SUBJECT, subject)
            }
        }
        val chooser = Intent.createChooser(sendIntent, subject ?: "Deep Sky")
        val launchContext = activity ?: context
        if (activity == null) {
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            launchContext.startActivity(chooser)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    @Suppress("DEPRECATION")
    private fun handleScanQrCode(call: MethodCall, result: MethodChannel.Result) {
        val hostActivity = activity
        if (hostActivity == null) {
            result.error("camera_unavailable", "No host activity available to launch camera scanner.", null)
            return
        }
        pendingScanResult?.success(null)
        pendingScanResult = result

        val scannerIntent = Intent(hostActivity, QrScannerActivity::class.java).apply {
            call.argument<String>("title")?.let { putExtra(QrScannerActivity.EXTRA_TITLE, it) }
            call.argument<String>("hint")?.let { putExtra(QrScannerActivity.EXTRA_HINT, it) }
            call.argument<String>("cancelLabel")?.let { putExtra(QrScannerActivity.EXTRA_CANCEL_LABEL, it) }
        }
        try {
            hostActivity.startActivityForResult(scannerIntent, REQ_SCAN_QR)
        } catch (_: Exception) {
            pendingScanResult = null
            result.error("camera_unavailable", "Unable to start QR scanner activity.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickDrawingPhotoSticker(result: MethodChannel.Result) {
        val hostActivity = activity
        if (hostActivity == null) {
            result.error("picker_unavailable", "No host activity available to launch photo picker.", null)
            return
        }
        pendingPickDrawingPhotoResult?.success(null)
        pendingPickDrawingPhotoResult = result

        val pickerIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                type = "image/*"
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
        }
        try {
            hostActivity.startActivityForResult(pickerIntent, REQ_PICK_DRAWING_PHOTO)
        } catch (_: Exception) {
            pendingPickDrawingPhotoResult = null
            result.error("picker_unavailable", "Unable to start system photo picker.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickCountdownCoverPhoto(result: MethodChannel.Result) {
        val hostActivity = activity
        if (hostActivity == null) {
            result.error("picker_unavailable", "No host activity available to launch photo picker.", null)
            return
        }
        pendingPickPhotoResult?.success(null)
        pendingPickPhotoResult = result

        val pickerIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                type = "image/*"
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
        }
        try {
            hostActivity.startActivityForResult(pickerIntent, REQ_PICK_COUNTDOWN_PHOTO)
        } catch (_: Exception) {
            pendingPickPhotoResult = null
            result.error("picker_unavailable", "Unable to start system photo picker.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickLockScreenBasePhoto(result: MethodChannel.Result) {
        val hostActivity = activity
        if (hostActivity == null) {
            result.error("picker_unavailable", "No host activity available to launch photo picker.", null)
            return
        }
        pendingPickLockBasePhotoResult?.success(null)
        pendingPickLockBasePhotoResult = result

        val pickerIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                type = "image/*"
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
        }
        try {
            hostActivity.startActivityForResult(pickerIntent, REQ_PICK_LOCK_BASE_PHOTO)
        } catch (_: Exception) {
            pendingPickLockBasePhotoResult = null
            result.error("picker_unavailable", "Unable to start system photo picker.", null)
        }
    }

    private fun handleLoadLockScreenBasePhotoPreview(result: MethodChannel.Result) {
        ioExecutor.execute {
            val preview = runCatching {
                if (!widgetCoordinator.hasLockScreenBasePhoto()) {
                    null
                } else {
                    val bytes = widgetCoordinator.lockBasePhotoFile().readBytes()
                    CountdownPhotoProcessor.createPreviewJpeg(bytes)
                }
            }.getOrNull()
            mainHandler.post { result.success(preview) }
        }
    }

    private fun handleSyncWidgetSnapshot(call: MethodCall, result: MethodChannel.Result) {
        val rawProjection = call.argument<Map<*, *>>("projection")
        if (rawProjection == null) {
            result.error("invalid_args", "Missing widget projection payload.", null)
            return
        }
        val projection = WidgetProjection.fromMap(rawProjection)
        val thumbBytes = call.argument<ByteArray>("coverThumbnailBytes")
        val drawingPreviewBytes = call.argument<ByteArray>("drawingPreviewBytes")
        val fromBackground = call.argument<Boolean>("fromBackground") ?: false
        ioExecutor.execute {
            val applied = runCatching {
                widgetCoordinator.saveProjectionAndRefresh(
                    projection = projection,
                    coverThumbnailBytes = thumbBytes,
                    drawingPreviewBytes = drawingPreviewBytes,
                    fromBackground = fromBackground,
                )
            }.getOrElse { err ->
                mainHandler.post {
                    result.error("widget_sync_failed", err.message ?: "Failed to sync widget.", null)
                }
                return@execute
            }
            mainHandler.post { result.success(applied) }
        }
    }

    private fun handleApplyLockScreenWallpaper(call: MethodCall, result: MethodChannel.Result) {
        val enabled = call.argument<Boolean>("enabled") ?: false
        val backdropMode = call.argument<String>("backdropMode") ?: HomeWidgetCoordinator.BACKDROP_SKY
        val offsetPercent = call.argument<Number>("verticalOffsetPercent")?.toInt()
            ?: widgetCoordinator.getLockScreenOffsetPercent()
        val horizontalOffsetPercent = call.argument<Number>("horizontalOffsetPercent")?.toInt()
            ?: widgetCoordinator.getLockScreenHorizontalOffsetPercent()
        val cardShape = call.argument<String>("cardShape")?.let {
            LockScreenLayoutCalculator.CardShape.fromStorage(it)
        } ?: widgetCoordinator.getLockScreenCardShape()
        val scalePercent = call.argument<Number>("scalePercent")?.toInt()
            ?: widgetCoordinator.getLockScreenScalePercent()
        val countdownEnabled = call.argument<Boolean>("countdownEnabled")
            ?: widgetCoordinator.isLockCountdownEnabled()
        val drawingEnabled = call.argument<Boolean>("drawingEnabled")
            ?: widgetCoordinator.isLockDrawingEnabled()
        val drawingShape = call.argument<String>("drawingShape")?.let {
            LockScreenLayoutCalculator.CardShape.fromStorage(it)
        } ?: widgetCoordinator.getLockDrawingShape()
        val drawingScalePercent = call.argument<Number>("drawingScalePercent")?.toInt()
            ?: widgetCoordinator.getLockDrawingScalePercent()
        val drawingHorizontalOffsetPercent = call.argument<Number>("drawingHorizontalOffsetPercent")?.toInt()
            ?: widgetCoordinator.getLockDrawingHorizontalOffsetPercent()
        val drawingVerticalOffsetPercent = call.argument<Number>("drawingVerticalOffsetPercent")?.toInt()
            ?: widgetCoordinator.getLockDrawingVerticalOffsetPercent()
        ioExecutor.execute {
            val outcome = runCatching {
                widgetCoordinator.setLockScreenWallpaperConfig(
                    enabled = enabled,
                    backdropMode = backdropMode,
                    offsetPercent = offsetPercent,
                    horizontalOffsetPercent = horizontalOffsetPercent,
                    cardShape = cardShape,
                    scalePercent = scalePercent,
                    countdownEnabled = countdownEnabled,
                    drawingEnabled = drawingEnabled,
                    drawingShape = drawingShape,
                    drawingScalePercent = drawingScalePercent,
                    drawingHorizontalOffsetPercent = drawingHorizontalOffsetPercent,
                    drawingVerticalOffsetPercent = drawingVerticalOffsetPercent,
                )
                if (enabled) {
                    lockScreenCoordinator.composeAndApplyIfEnabled(force = true)
                } else {
                    lockScreenCoordinator.clearLockScreenWallpaper(deleteBasePhoto = false)
                }
            }
            mainHandler.post {
                outcome
                    .onSuccess { applied -> result.success(applied) }
                    .onFailure { err ->
                        result.error(
                            "wallpaper_failed",
                            err.message ?: "Failed to update lock-screen wallpaper.",
                            null,
                        )
                    }
            }
        }
    }

    private fun handleClearLockScreenWallpaper(call: MethodCall, result: MethodChannel.Result) {
        val deleteBasePhoto = call.argument<Boolean>("deleteBasePhoto") ?: false
        ioExecutor.execute {
            val cleared = runCatching {
                lockScreenCoordinator.clearLockScreenWallpaper(deleteBasePhoto = deleteBasePhoto)
            }.getOrDefault(false)
            mainHandler.post { result.success(cleared) }
        }
    }

    private fun handleSyncCountdownReminders(call: MethodCall, result: MethodChannel.Result) {
        val rawItems = call.argument<List<Map<String, Any?>>>("reminders").orEmpty()
        val specs = rawItems.mapNotNull { entry ->
            val id = (entry["id"] as? String)?.trim().orEmpty()
            val triggerAt = (entry["triggerAtEpochMs"] as? Number)?.toLong() ?: 0L
            val kind = (entry["kind"] as? String)?.trim().orEmpty()
            if (id.isNotEmpty() && triggerAt > 0L && kind.isNotEmpty()) {
                CountdownReminderCoordinator.ReminderSpec(
                    id = id,
                    triggerAtEpochMs = triggerAt,
                    kind = kind,
                )
            } else {
                null
            }
        }
        reminderCoordinator.syncReminders(specs)
        result.success(null)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQ_PICK_LOCK_BASE_PHOTO) {
            val callback = pendingPickLockBasePhotoResult ?: return true
            pendingPickLockBasePhotoResult = null
            if (resultCode != Activity.RESULT_OK) {
                callback.success(null)
                return true
            }
            val uri = data?.data
            if (uri == null) {
                callback.success(null)
                return true
            }
            ioExecutor.execute {
                val processedPreview = runCatching {
                    val (targetW, targetH) = lockScreenCoordinator.targetCanvasSize()
                    val fullBytes = CountdownPhotoProcessor.processToExifStrippedLockScreenJpeg(
                        context = context,
                        uri = uri,
                        targetWidth = targetW,
                        targetHeight = targetH,
                    )
                    widgetCoordinator.saveLockScreenBasePhotoBytes(fullBytes)
                    if (widgetCoordinator.isLockScreenWallpaperEnabled()) {
                        lockScreenCoordinator.composeAndApplyIfEnabled()
                    }
                    CountdownPhotoProcessor.createPreviewJpeg(fullBytes)
                }
                mainHandler.post {
                    processedPreview
                        .onSuccess { bytes -> callback.success(bytes) }
                        .onFailure { err ->
                            callback.error(
                                "photo_processing_failed",
                                err.message ?: "Unable to process selected photo.",
                                null,
                            )
                        }
                }
            }
            return true
        }
        if (requestCode == REQ_PICK_DRAWING_PHOTO) {
            val callback = pendingPickDrawingPhotoResult ?: return true
            pendingPickDrawingPhotoResult = null
            if (resultCode != Activity.RESULT_OK) {
                callback.success(null)
                return true
            }
            val uri = data?.data
            if (uri == null) {
                callback.success(null)
                return true
            }
            ioExecutor.execute {
                val processed = runCatching {
                    CountdownPhotoProcessor.processToExifStrippedSquarePng(context, uri, 512)
                }
                mainHandler.post {
                    processed
                        .onSuccess { bytes -> callback.success(bytes) }
                        .onFailure { err ->
                            callback.error(
                                "photo_processing_failed",
                                err.message ?: "Unable to process selected photo.",
                                null,
                            )
                        }
                }
            }
            return true
        }
        if (requestCode == REQ_PICK_COUNTDOWN_PHOTO) {
            val callback = pendingPickPhotoResult ?: return true
            pendingPickPhotoResult = null
            if (resultCode != Activity.RESULT_OK) {
                callback.success(null)
                return true
            }
            val uri = data?.data
            if (uri == null) {
                callback.success(null)
                return true
            }
            ioExecutor.execute {
                val processed = runCatching {
                    CountdownPhotoProcessor.processToExifStripped16x9Jpeg(context, uri)
                }
                mainHandler.post {
                    processed
                        .onSuccess { bytes -> callback.success(bytes) }
                        .onFailure { err ->
                            callback.error(
                                "photo_processing_failed",
                                err.message ?: "Unable to process selected photo.",
                                null,
                            )
                        }
                }
            }
            return true
        }
        if (requestCode != REQ_SCAN_QR) {
            return false
        }
        val callback = pendingScanResult ?: return true
        pendingScanResult = null
        if (resultCode == Activity.RESULT_OK) {
            val payload = data?.getStringExtra(QrScannerActivity.EXTRA_RESULT_PAYLOAD)?.trim()
            callback.success(payload?.takeIf { it.isNotEmpty() })
        } else {
            val errCode = data?.getStringExtra(QrScannerActivity.EXTRA_ERROR_CODE)
            if (errCode != null) {
                callback.error(errCode, "QR scanner aborted ($errCode).", null)
            } else {
                callback.success(null)
            }
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun buildCapabilitiesMap(): Map<String, Any> {
        val packageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.PackageInfoFlags.of(0),
            )
        } else {
            context.packageManager.getPackageInfo(context.packageName, 0)
        }

        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageInfo.longVersionCode
        } else {
            packageInfo.versionCode.toLong()
        }

        return mapOf(
            "packageName" to context.packageName,
            "androidApiLevel" to Build.VERSION.SDK_INT,
            "versionName" to (packageInfo.versionName ?: ""),
            "versionCode" to versionCode,
            "supportsRequestInstallPackages" to installerCoordinator.supportsInAppInstall(),
            "widgetSubsystemReady" to widgetCoordinator.isReady(),
            "pushSubsystemReady" to pushCoordinator.isReady(),
        )
    }
}
