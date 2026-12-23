package com.vectevo.deep_sky.platform.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.util.Log
import com.vectevo.deep_sky.platform.PlatformBridgePlugin
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID

/**
 * App-private persistence, tick scheduling, pin helper, and wipe coordinator for
 * Android widgets and the opt-in `FLAG_LOCK` lock-screen wallpaper composer
 * (`S5b-AND-01`, `F-13`, `S-01`, `S-02`, `S-03`, `AD-06`, `ADR-0015`).
 */
class HomeWidgetCoordinator(private val context: Context) {

    companion object {
        private const val TAG = "HomeWidgetCoord"
        private const val PREFS_NAME = "deep_sky_home_widgets"
        private const val KEY_PROJECTION_JSON = "projection_json"
        private const val KEY_LOCK_WALLPAPER_ENABLED = "lock_wallpaper_enabled"
        private const val KEY_LOCK_WALLPAPER_BACKDROP = "lock_wallpaper_backdrop"
        private const val KEY_LOCK_WALLPAPER_OFFSET_PCT = "lock_wallpaper_offset_pct"
        private const val KEY_LOCK_WALLPAPER_OFFSET_X_PCT = "lock_wallpaper_offset_x_pct"
        private const val KEY_LOCK_WALLPAPER_SHAPE = "lock_wallpaper_shape"
        private const val KEY_LOCK_WALLPAPER_SCALE_PCT = "lock_wallpaper_scale_pct"
        private const val KEY_LOCK_WALLPAPER_APPLIED_ONCE = "lock_wallpaper_applied_once"
        private const val KEY_LOCK_WALLPAPER_LAST_FINGERPRINT = "lock_wallpaper_last_fingerprint"
        private const val KEY_LOCK_BASE_PHOTO_HASH = "lock_base_photo_hash"
        private const val KEY_COVER_THUMB_HASH = "cover_thumb_hash"
        private const val KEY_COVER_THUMB_COUNTDOWN_ID = "cover_thumb_countdown_id"
        private const val KEY_DRAWING_PREVIEW_HASH = "drawing_preview_hash"
        private const val KEY_DRAWING_PREVIEW_ID = "drawing_preview_id"
        private const val KEY_LOCK_COUNTDOWN_ENABLED = "lock_countdown_enabled"
        private const val KEY_LOCK_DRAWING_ENABLED = "lock_drawing_enabled"
        private const val KEY_LOCK_DRAWING_SHAPE = "lock_drawing_shape"
        private const val KEY_LOCK_DRAWING_SCALE_PCT = "lock_drawing_scale_pct"
        private const val KEY_LOCK_DRAWING_OFFSET_X_PCT = "lock_drawing_offset_x_pct"
        private const val KEY_LOCK_DRAWING_OFFSET_Y_PCT = "lock_drawing_offset_y_pct"
        private const val WIDGET_MEDIA_DIR = "deep_sky_widgets"
        private const val COVER_THUMB_FILE = "countdown_cover.jpg"
        private const val DRAWING_PREVIEW_FILE = "drawing_preview.png"
        private const val LOCK_BASE_FILE = "lock_base.jpg"
        private const val TICK_REQUEST_CODE = 64010
        const val ACTION_WIDGET_TICK = "com.vectevo.deep_sky.action.WIDGET_TICK"
        const val BACKDROP_SKY = "sky"
        const val BACKDROP_PHOTO = "photo"
        const val WIDGET_VARIANT_CARD = "card"
        const val WIDGET_VARIANT_CARDLESS = "cardless"

        /**
         * Process-wide lock serializing widget projection writes, cover thumbnail updates,
         * `FLAG_LOCK` wallpaper composition/apply, and `clearAll()` (`R5b-02`, `S-03`).
         */
        val stateLock = Any()
    }

    private val appContext: Context = context.applicationContext

    private val prefs by lazy {
        appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    private val alarmManager: AlarmManager?
        get() = appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    fun isReady(): Boolean = true

    fun mediaDir(): File {
        val dir = File(appContext.noBackupFilesDir, WIDGET_MEDIA_DIR)
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return dir
    }

    fun coverThumbnailFile(): File = File(mediaDir(), COVER_THUMB_FILE)

    fun drawingPreviewFile(): File = File(mediaDir(), DRAWING_PREVIEW_FILE)

    fun loadDrawingPreviewFile(): File? {
        val f = File(appContext.noBackupFilesDir, "$WIDGET_MEDIA_DIR/$DRAWING_PREVIEW_FILE")
        return if (f.isFile && f.length() > 0L) f else null
    }

    fun getDrawingPreviewHash(): String {
        val f = loadDrawingPreviewFile() ?: return "none"
        val stored = prefs.getString(KEY_DRAWING_PREVIEW_HASH, null)
        if (!stored.isNullOrEmpty()) {
            return stored
        }
        return "${f.length()}:${f.lastModified()}"
    }

    fun isLockCountdownEnabled(): Boolean =
        prefs.getBoolean(KEY_LOCK_COUNTDOWN_ENABLED, true)

    fun isLockDrawingEnabled(): Boolean =
        prefs.getBoolean(KEY_LOCK_DRAWING_ENABLED, false)

    fun getLockDrawingShape(): LockScreenLayoutCalculator.CardShape {
        val raw = prefs.getString(KEY_LOCK_DRAWING_SHAPE, LockScreenLayoutCalculator.CardShape.CARD.storageValue)
        return if (raw == LockScreenLayoutCalculator.CardShape.CARDLESS.storageValue) {
            LockScreenLayoutCalculator.CardShape.CARDLESS
        } else {
            LockScreenLayoutCalculator.CardShape.CARD
        }
    }

    fun getLockDrawingScalePercent(): Int =
        LockScreenLayoutCalculator.clampScalePercent(
            prefs.getInt(KEY_LOCK_DRAWING_SCALE_PCT, LockScreenLayoutCalculator.DEFAULT_SCALE_PERCENT),
        )

    fun getLockDrawingHorizontalOffsetPercent(): Int =
        LockScreenLayoutCalculator.clampOffsetPercent(
            prefs.getInt(KEY_LOCK_DRAWING_OFFSET_X_PCT, LockScreenLayoutCalculator.DEFAULT_HORIZONTAL_PERCENT),
        )

    fun getLockDrawingVerticalOffsetPercent(): Int =
        LockScreenLayoutCalculator.clampOffsetPercent(
            prefs.getInt(KEY_LOCK_DRAWING_OFFSET_Y_PCT, 76),
        )

    fun lockBasePhotoFile(): File = File(mediaDir(), LOCK_BASE_FILE)

    fun hasLockScreenBasePhoto(): Boolean {
        val f = File(appContext.noBackupFilesDir, "$WIDGET_MEDIA_DIR/$LOCK_BASE_FILE")
        return f.isFile && f.length() > 0L
    }

    fun isLockScreenWallpaperEnabled(): Boolean =
        prefs.getBoolean(KEY_LOCK_WALLPAPER_ENABLED, false)

    fun getLockScreenBackdropMode(): String {
        val raw = prefs.getString(KEY_LOCK_WALLPAPER_BACKDROP, BACKDROP_SKY)
        return if (raw == BACKDROP_PHOTO) BACKDROP_PHOTO else BACKDROP_SKY
    }

    fun getLockScreenOffsetPercent(): Int =
        LockScreenLayoutCalculator.clampOffsetPercent(
            prefs.getInt(
                KEY_LOCK_WALLPAPER_OFFSET_PCT,
                LockScreenLayoutCalculator.DEFAULT_VERTICAL_PERCENT,
            ),
        )

    fun getLockScreenHorizontalOffsetPercent(): Int =
        LockScreenLayoutCalculator.clampOffsetPercent(
            prefs.getInt(
                KEY_LOCK_WALLPAPER_OFFSET_X_PCT,
                LockScreenLayoutCalculator.DEFAULT_HORIZONTAL_PERCENT,
            ),
        )

    fun getLockScreenCardShape(): LockScreenLayoutCalculator.CardShape =
        LockScreenLayoutCalculator.CardShape.fromStorage(
            prefs.getString(KEY_LOCK_WALLPAPER_SHAPE, LockScreenLayoutCalculator.CardShape.CARD.storageValue),
        )

    fun getLockScreenScalePercent(): Int =
        LockScreenLayoutCalculator.clampScalePercent(
            prefs.getInt(
                KEY_LOCK_WALLPAPER_SCALE_PCT,
                LockScreenLayoutCalculator.DEFAULT_SCALE_PERCENT,
            ),
        )

    fun wasLockScreenWallpaperApplied(): Boolean =
        prefs.getBoolean(KEY_LOCK_WALLPAPER_APPLIED_ONCE, false)

    fun setLockScreenWallpaperConfig(
        enabled: Boolean,
        backdropMode: String,
        offsetPercent: Int,
        horizontalOffsetPercent: Int = getLockScreenHorizontalOffsetPercent(),
        cardShape: LockScreenLayoutCalculator.CardShape = getLockScreenCardShape(),
        scalePercent: Int = getLockScreenScalePercent(),
        countdownEnabled: Boolean = isLockCountdownEnabled(),
        drawingEnabled: Boolean = isLockDrawingEnabled(),
        drawingShape: LockScreenLayoutCalculator.CardShape = getLockDrawingShape(),
        drawingScalePercent: Int = getLockDrawingScalePercent(),
        drawingHorizontalOffsetPercent: Int = getLockDrawingHorizontalOffsetPercent(),
        drawingVerticalOffsetPercent: Int = getLockDrawingVerticalOffsetPercent(),
    ) {
        val cleanMode = if (backdropMode == BACKDROP_PHOTO) BACKDROP_PHOTO else BACKDROP_SKY
        val cleanOffsetY = LockScreenLayoutCalculator.clampOffsetPercent(offsetPercent)
        val cleanOffsetX = LockScreenLayoutCalculator.clampOffsetPercent(horizontalOffsetPercent)
        val cleanScale = LockScreenLayoutCalculator.clampScalePercent(scalePercent)
        val cleanDrawingShape = if (drawingShape == LockScreenLayoutCalculator.CardShape.CARDLESS) {
            LockScreenLayoutCalculator.CardShape.CARDLESS
        } else {
            LockScreenLayoutCalculator.CardShape.CARD
        }
        prefs.edit()
            .putBoolean(KEY_LOCK_WALLPAPER_ENABLED, enabled)
            .putString(KEY_LOCK_WALLPAPER_BACKDROP, cleanMode)
            .putInt(KEY_LOCK_WALLPAPER_OFFSET_PCT, cleanOffsetY)
            .putInt(KEY_LOCK_WALLPAPER_OFFSET_X_PCT, cleanOffsetX)
            .putString(KEY_LOCK_WALLPAPER_SHAPE, cardShape.storageValue)
            .putInt(KEY_LOCK_WALLPAPER_SCALE_PCT, cleanScale)
            .putBoolean(KEY_LOCK_COUNTDOWN_ENABLED, countdownEnabled)
            .putBoolean(KEY_LOCK_DRAWING_ENABLED, drawingEnabled)
            .putString(KEY_LOCK_DRAWING_SHAPE, cleanDrawingShape.storageValue)
            .putInt(KEY_LOCK_DRAWING_SCALE_PCT, LockScreenLayoutCalculator.clampScalePercent(drawingScalePercent))
            .putInt(KEY_LOCK_DRAWING_OFFSET_X_PCT, LockScreenLayoutCalculator.clampOffsetPercent(drawingHorizontalOffsetPercent))
            .putInt(KEY_LOCK_DRAWING_OFFSET_Y_PCT, LockScreenLayoutCalculator.clampOffsetPercent(drawingVerticalOffsetPercent))
            .apply()
    }

    fun markLockScreenWallpaperApplied(applied: Boolean) {
        prefs.edit().putBoolean(KEY_LOCK_WALLPAPER_APPLIED_ONCE, applied).apply()
    }

    fun getLastLockScreenWallpaperFingerprint(): String? =
        prefs.getString(KEY_LOCK_WALLPAPER_LAST_FINGERPRINT, null)

    fun setLastLockScreenWallpaperFingerprint(fingerprint: String?) {
        val editor = prefs.edit()
        if (fingerprint == null) {
            editor.remove(KEY_LOCK_WALLPAPER_LAST_FINGERPRINT)
        } else {
            editor.putString(KEY_LOCK_WALLPAPER_LAST_FINGERPRINT, fingerprint)
        }
        editor.apply()
    }

    fun getLockScreenBasePhotoHash(): String {
        if (!hasLockScreenBasePhoto()) {
            return "none"
        }
        val stored = prefs.getString(KEY_LOCK_BASE_PHOTO_HASH, null)
        if (!stored.isNullOrEmpty()) {
            return stored
        }
        val f = lockBasePhotoFile()
        return "${f.length()}:${f.lastModified()}"
    }

    fun getCoverThumbnailHash(): String {
        val f = loadCoverThumbnailFile() ?: return "none"
        val stored = prefs.getString(KEY_COVER_THUMB_HASH, null)
        if (!stored.isNullOrEmpty()) {
            return stored
        }
        return "${f.length()}:${f.lastModified()}"
    }

    private fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) {
            sb.append(String.format(Locale.US, "%02x", b))
        }
        return sb.toString()
    }

    fun saveLockScreenBasePhotoBytes(bytes: ByteArray) {
        synchronized(stateLock) {
            val target = lockBasePhotoFile()
            val tmp = File(target.parentFile, "$LOCK_BASE_FILE.${UUID.randomUUID()}.tmp")
            FileOutputStream(tmp).use { it.write(bytes) }
            if (!tmp.renameTo(target)) {
                tmp.copyTo(target, overwrite = true)
                tmp.delete()
            }
            prefs.edit().putString(KEY_LOCK_BASE_PHOTO_HASH, sha256Hex(bytes)).apply()
        }
    }

    fun deleteLockScreenBasePhoto() {
        val f = File(appContext.noBackupFilesDir, "$WIDGET_MEDIA_DIR/$LOCK_BASE_FILE")
        if (f.exists()) {
            f.delete()
        }
        val tmp = File(appContext.noBackupFilesDir, "$WIDGET_MEDIA_DIR/$LOCK_BASE_FILE.tmp")
        if (tmp.exists()) {
            tmp.delete()
        }
        prefs.edit().remove(KEY_LOCK_BASE_PHOTO_HASH).apply()
    }

    fun loadProjection(): WidgetProjection =
        WidgetProjection.fromJsonString(prefs.getString(KEY_PROJECTION_JSON, null))

    fun loadCoverThumbnailFile(): File? {
        val f = File(appContext.noBackupFilesDir, "$WIDGET_MEDIA_DIR/$COVER_THUMB_FILE")
        return if (f.isFile && f.length() > 0L) f else null
    }

    fun getActiveWidgetIds(): IntArray {
        val manager = AppWidgetManager.getInstance(appContext) ?: return IntArray(0)
        val cardIds = manager.getAppWidgetIds(
            ComponentName(appContext, CountdownWidgetProvider::class.java),
        )
        val cardlessIds = manager.getAppWidgetIds(
            ComponentName(appContext, CountdownCardlessWidgetProvider::class.java),
        )
        val drawingCardIds = manager.getAppWidgetIds(
            ComponentName(appContext, DrawingWidgetProvider::class.java),
        )
        val drawingCardlessIds = manager.getAppWidgetIds(
            ComponentName(appContext, DrawingCardlessWidgetProvider::class.java),
        )
        return cardIds + cardlessIds + drawingCardIds + drawingCardlessIds
    }

    fun hasActiveWidgets(): Boolean = getActiveWidgetIds().isNotEmpty()

    fun needsBackgroundRefresh(): Boolean =
        hasActiveWidgets() || isLockScreenWallpaperEnabled()

    /**
     * Persists [projection] + optional downscaled cover thumbnail and refreshes placed widgets
     * and (if opted in) the `FLAG_LOCK` lock-screen wallpaper (`ADR-0015`).
     *
     * Returns `false` if a background worker yielded because the foreground Flutter engine
     * attached mid-flight.
     */
    fun saveProjectionAndRefresh(
        projection: WidgetProjection,
        coverThumbnailBytes: ByteArray?,
        drawingPreviewBytes: ByteArray? = null,
        fromBackground: Boolean = false,
    ): Boolean {
        synchronized(stateLock) {
            if (fromBackground && PlatformBridgePlugin.isForegroundEngineAttached()) {
                Log.i(TAG, "Yielding background widget projection write to active foreground engine.")
                return false
            }

            // R5b-06: Do not persist plaintext countdown details or decrypted cover thumbnails
            // on disk when neither a widget nor the lock-screen wallpaper is active.
            if (!needsBackgroundRefresh()) {
                val coverFile = coverThumbnailFile()
                if (coverFile.exists()) {
                    coverFile.delete()
                }
                val drawingFile = drawingPreviewFile()
                if (drawingFile.exists()) {
                    drawingFile.delete()
                }
                prefs.edit()
                    .remove(KEY_PROJECTION_JSON)
                    .remove(KEY_COVER_THUMB_HASH)
                    .remove(KEY_COVER_THUMB_COUNTDOWN_ID)
                    .remove(KEY_DRAWING_PREVIEW_HASH)
                    .remove(KEY_DRAWING_PREVIEW_ID)
                    .apply()
                cancelTickAlarm()
                return true
            }

            val cleanProjection = projection.copy(
                schemaVersion = WidgetProjection.CURRENT_SCHEMA_VERSION,
            )
            prefs.edit()
                .putString(KEY_PROJECTION_JSON, cleanProjection.toJson().toString())
                .apply()

            val thumbBytes = coverThumbnailBytes?.takeIf {
                cleanProjection.paired &&
                    !cleanProjection.isDiscreetOnly &&
                    cleanProjection.countdown?.hasCoverThumbnail == true &&
                    it.isNotEmpty()
            }

            val coverFile = coverThumbnailFile()
            val expectedCountdownId = cleanProjection.countdown?.countdownId
            val shouldHaveCover = cleanProjection.paired &&
                !cleanProjection.isDiscreetOnly &&
                cleanProjection.countdown?.hasCoverThumbnail == true &&
                !expectedCountdownId.isNullOrEmpty()
            if (thumbBytes != null && shouldHaveCover) {
                val newHash = sha256Hex(thumbBytes)
                val storedHash = prefs.getString(KEY_COVER_THUMB_HASH, null)
                val storedCountdownId = prefs.getString(KEY_COVER_THUMB_COUNTDOWN_ID, null)
                if (!coverFile.isFile || storedHash != newHash || storedCountdownId != expectedCountdownId) {
                    val tmp = File(coverFile.parentFile, "$COVER_THUMB_FILE.${UUID.randomUUID()}.tmp")
                    FileOutputStream(tmp).use { it.write(thumbBytes) }
                    if (!tmp.renameTo(coverFile)) {
                        tmp.copyTo(coverFile, overwrite = true)
                        tmp.delete()
                    }
                    prefs.edit()
                        .putString(KEY_COVER_THUMB_HASH, newHash)
                        .putString(KEY_COVER_THUMB_COUNTDOWN_ID, expectedCountdownId)
                        .apply()
                }
            } else if (!shouldHaveCover ||
                prefs.getString(KEY_COVER_THUMB_COUNTDOWN_ID, null) != expectedCountdownId
            ) {
                if (coverFile.exists()) {
                    coverFile.delete()
                }
                prefs.edit()
                    .remove(KEY_COVER_THUMB_HASH)
                    .remove(KEY_COVER_THUMB_COUNTDOWN_ID)
                    .apply()
            }

            val drawingBytes = drawingPreviewBytes?.takeIf {
                cleanProjection.paired &&
                    !cleanProjection.isDiscreetOnly &&
                    cleanProjection.drawing?.hasPreviewImage == true &&
                    it.isNotEmpty()
            }
            val drawingFile = drawingPreviewFile()
            val expectedDrawingId = cleanProjection.drawing?.drawingId
            val shouldHaveDrawing = cleanProjection.paired &&
                !cleanProjection.isDiscreetOnly &&
                cleanProjection.drawing?.hasPreviewImage == true &&
                !expectedDrawingId.isNullOrEmpty()
            if (drawingBytes != null && shouldHaveDrawing) {
                val newHash = sha256Hex(drawingBytes)
                val storedHash = prefs.getString(KEY_DRAWING_PREVIEW_HASH, null)
                val storedDrawingId = prefs.getString(KEY_DRAWING_PREVIEW_ID, null)
                if (!drawingFile.isFile || storedHash != newHash || storedDrawingId != expectedDrawingId) {
                    val tmp = File(drawingFile.parentFile, "$DRAWING_PREVIEW_FILE.${UUID.randomUUID()}.tmp")
                    FileOutputStream(tmp).use { it.write(drawingBytes) }
                    if (!tmp.renameTo(drawingFile)) {
                        tmp.copyTo(drawingFile, overwrite = true)
                        tmp.delete()
                    }
                    prefs.edit()
                        .putString(KEY_DRAWING_PREVIEW_HASH, newHash)
                        .putString(KEY_DRAWING_PREVIEW_ID, expectedDrawingId)
                        .apply()
                }
            } else if (!shouldHaveDrawing ||
                prefs.getString(KEY_DRAWING_PREVIEW_ID, null) != expectedDrawingId
            ) {
                if (drawingFile.exists()) {
                    drawingFile.delete()
                }
                prefs.edit()
                    .remove(KEY_DRAWING_PREVIEW_HASH)
                    .remove(KEY_DRAWING_PREVIEW_ID)
                    .apply()
            }

            refreshAllWidgetsAndRescheduleTick()
            if (isLockScreenWallpaperEnabled()) {
                runCatching {
                    LockScreenWallpaperCoordinator(appContext).composeAndApplyIfEnabled(force = false)
                }.onFailure { err ->
                    Log.w(TAG, "Failed to update lock-screen wallpaper after projection sync", err)
                }
            }
            return true
        }
    }

    fun refreshAllWidgetsAndRescheduleTick() {
        CountdownWidgetProvider.updateAllWidgets(appContext)
        CountdownCardlessWidgetProvider.updateAllWidgets(appContext)
        DrawingWidgetProvider.updateAllWidgets(appContext)
        DrawingCardlessWidgetProvider.updateAllWidgets(appContext)
        scheduleNextTickIfNeeded()
    }

    fun scheduleNextTickIfNeeded() {
        val projection = loadProjection()
        val countdown = projection.countdown
        if (!projection.paired || countdown == null || !needsBackgroundRefresh()) {
            cancelTickAlarm()
            return
        }
        val nowMs = System.currentTimeMillis()
        val nextMs = CountdownWidgetFormatter.computeNextTickEpochMs(
            targetAtEpochMs = countdown.targetAtEpochMs,
            nowMs = nowMs,
        )
        if (nextMs == null) {
            cancelTickAlarm()
            return
        }
        val am = alarmManager ?: return
        val pi = buildTickPendingIntent(PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        // Use RTC (not RTC_WAKEUP) so widget ticks stay battery-friendly (ADR-0015).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            am.setAndAllowWhileIdle(AlarmManager.RTC, nextMs, pi)
        } else {
            am.set(AlarmManager.RTC, nextMs, pi)
        }
    }

    fun cancelTickAlarm() {
        val am = alarmManager ?: return
        val pi = buildTickPendingIntent(PendingIntent.FLAG_NO_CREATE) ?: return
        am.cancel(pi)
        pi.cancel()
    }

    private fun buildTickPendingIntent(flags: Int): PendingIntent? {
        val intent = Intent(appContext, WidgetTickReceiver::class.java).apply {
            action = ACTION_WIDGET_TICK
        }
        return PendingIntent.getBroadcast(
            appContext,
            TICK_REQUEST_CODE,
            intent,
            flags or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun requestPinCountdownWidget(variant: String = WIDGET_VARIANT_CARD): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        val manager = AppWidgetManager.getInstance(appContext) ?: return false
        if (!manager.isRequestPinAppWidgetSupported) {
            return false
        }
        val providerClass = if (variant.trim().lowercase() == WIDGET_VARIANT_CARDLESS) {
            CountdownCardlessWidgetProvider::class.java
        } else {
            CountdownWidgetProvider::class.java
        }
        val provider = ComponentName(appContext, providerClass)
        return runCatching {
            manager.requestPinAppWidget(provider, null, null)
        }.getOrDefault(false)
    }

    fun requestPinDrawingWidget(variant: String = WIDGET_VARIANT_CARD): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        val manager = AppWidgetManager.getInstance(appContext) ?: return false
        if (!manager.isRequestPinAppWidgetSupported) {
            return false
        }
        val providerClass = if (variant.trim().lowercase() == WIDGET_VARIANT_CARDLESS) {
            DrawingCardlessWidgetProvider::class.java
        } else {
            DrawingWidgetProvider::class.java
        }
        val provider = ComponentName(appContext, providerClass)
        return runCatching {
            manager.requestPinAppWidget(provider, null, null)
        }.getOrDefault(false)
    }

    fun getCapabilitiesMap(): Map<String, Any> {
        val manager = AppWidgetManager.getInstance(appContext)
        val canPin = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager != null) {
            runCatching { manager.isRequestPinAppWidgetSupported }.getOrDefault(false)
        } else {
            false
        }
        val supportsLockWidgets = Build.VERSION.SDK_INT >= 36
        val (canvasW, canvasH) = LockScreenWallpaperCoordinator(appContext).targetCanvasSize()
        return mapOf(
            "supported" to true,
            "canPinAppWidget" to canPin,
            "activeWidgetCount" to getActiveWidgetIds().size,
            "supportsLockScreenWidgets" to supportsLockWidgets,
            "supportsLockScreenWallpaper" to true,
            "lockScreenWallpaperEnabled" to isLockScreenWallpaperEnabled(),
            "backdropMode" to getLockScreenBackdropMode(),
            "verticalOffsetPercent" to getLockScreenOffsetPercent(),
            "horizontalOffsetPercent" to getLockScreenHorizontalOffsetPercent(),
            "cardShape" to getLockScreenCardShape().storageValue,
            "scalePercent" to getLockScreenScalePercent(),
            "lockCountdownEnabled" to isLockCountdownEnabled(),
            "lockDrawingEnabled" to isLockDrawingEnabled(),
            "drawingShape" to getLockDrawingShape().storageValue,
            "drawingScalePercent" to getLockDrawingScalePercent(),
            "drawingHorizontalOffsetPercent" to getLockDrawingHorizontalOffsetPercent(),
            "drawingVerticalOffsetPercent" to getLockDrawingVerticalOffsetPercent(),
            "canvasWidth" to canvasW,
            "canvasHeight" to canvasH,
            "hasLockScreenBasePhoto" to hasLockScreenBasePhoto(),
        )
    }

    fun localizedContext(languageCode: String): Context {
        val lang = if (languageCode == "en") "en" else "it"
        val config = Configuration(appContext.resources.configuration)
        config.setLocale(Locale.forLanguageTag(lang))
        return appContext.createConfigurationContext(config)
    }

    /**
     * Atomically clears all persisted widget projections, thumbnails, base photos,
     * tick alarms, placed widgets, and Deep Sky `FLAG_LOCK` wallpaper (`S-03`, `AD-06`, `ADR-0015`).
     */
    fun clearAll() {
        synchronized(stateLock) {
            cancelTickAlarm()
            runCatching {
                LockScreenWallpaperCoordinator(appContext).clearLockScreenWallpaper(deleteBasePhoto = true)
            }
            prefs.edit().clear().apply()
            val media = File(appContext.noBackupFilesDir, WIDGET_MEDIA_DIR)
            if (media.exists()) {
                media.deleteRecursively()
            }
            CountdownWidgetProvider.updateAllWidgets(appContext)
            CountdownCardlessWidgetProvider.updateAllWidgets(appContext)
            DrawingWidgetProvider.updateAllWidgets(appContext)
            DrawingCardlessWidgetProvider.updateAllWidgets(appContext)
        }
    }
}
