package com.vectevo.deep_sky.platform.widget

import android.app.WallpaperManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.text.TextPaint
import android.text.TextUtils
import android.util.DisplayMetrics
import android.view.WindowManager
import com.vectevo.deep_sky.R
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Pluggable lock-screen card renderer interface (`ADR-0015`) so `S3-6` (*Turn-based drawing*)
 * can draw onto the same `FLAG_LOCK` wallpaper surface without reworking composition or storage.
 */
interface LockScreenCardRenderer {
    fun render(
        canvas: Canvas,
        bounds: LockScreenLayoutCalculator.CardBounds,
        projection: WidgetProjection,
        coverBitmap: Bitmap?,
        localizedCtx: Context,
        nowMs: Long,
    )
}

/**
 * Opt-in static lock-screen wallpaper composer (`WallpaperManager.FLAG_LOCK`, `S5b-AND-01`,
 * `S-02`, `S-05`, `P-07`, `ADR-0015`).
 *
 * Never touches the Home Screen wallpaper, defaults to `S-02` discreet mode on the lock screen,
 * and never alters the wallpaper unless explicitly enabled by the user on this device.
 */
class LockScreenWallpaperCoordinator(
    private val context: Context,
    private val cardRenderer: LockScreenCardRenderer = CountdownLockScreenCardRenderer(),
) {
    companion object {
        /**
         * Computes a deterministic semantic fingerprint of all inputs that affect the rendered
         * `FLAG_LOCK` wallpaper pixels so redundant [WallpaperManager.setBitmap] calls (which
         * trigger Android 12+ Material You / Monet Activity recreations) are skipped.
         */
        fun computeRenderFingerprint(
            projection: WidgetProjection,
            canvasWidth: Int,
            canvasHeight: Int,
            backdropMode: String,
            offsetPercent: Int,
            basePhotoHash: String,
            coverThumbnailHash: String,
            nowMs: Long,
            horizontalOffsetPercent: Int = LockScreenLayoutCalculator.DEFAULT_HORIZONTAL_PERCENT,
            cardShape: LockScreenLayoutCalculator.CardShape = LockScreenLayoutCalculator.CardShape.CARD,
            scalePercent: Int = LockScreenLayoutCalculator.DEFAULT_SCALE_PERCENT,
            countdownEnabled: Boolean = true,
            drawingEnabled: Boolean = false,
            drawingShape: LockScreenLayoutCalculator.CardShape = LockScreenLayoutCalculator.CardShape.CARD,
            drawingScalePercent: Int = LockScreenLayoutCalculator.DEFAULT_SCALE_PERCENT,
            drawingHorizontalOffsetPercent: Int = LockScreenLayoutCalculator.DEFAULT_HORIZONTAL_PERCENT,
            drawingVerticalOffsetPercent: Int = 76,
            drawingPreviewHash: String = "none",
        ): String {
            val discreet = !projection.showFullDetailsOnLockScreen
            val countdown = projection.countdown
            val phase = countdown?.let {
                CountdownWidgetFormatter.classifyPhase(it.targetAtEpochMs, nowMs)
            }
            val visibleCard = countdownEnabled &&
                projection.paired &&
                countdown != null &&
                phase != null &&
                phase != CountdownWidgetFormatter.CountdownPhase.EXPIRED

            val compactTime = cardShape == LockScreenLayoutCalculator.CardShape.CIRCLE ||
                cardShape == LockScreenLayoutCalculator.CardShape.SQUARE
            val cardPart = if (!visibleCard) {
                "card:none"
            } else {
                val timePart = if (phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY) {
                    "celebratory"
                } else {
                    CountdownWidgetFormatter.formatRemaining(
                        remainingMs = countdown.targetAtEpochMs - nowMs,
                        languageCode = projection.languageCode,
                        compact = compactTime,
                    )
                }
                if (discreet) {
                    "card:discreet|phase:${phase.name}|time:$timePart"
                } else {
                    val partnerPart = if (cardShape == LockScreenLayoutCalculator.CardShape.CARDLESS) {
                        "|partner:${projection.partnerInitial.orEmpty()}"
                    } else {
                        ""
                    }
                    "card:full|id:${countdown.countdownId}|phase:${phase.name}|time:$timePart|" +
                        "emoji:${countdown.emoji}|title:${countdown.title.orEmpty()}|" +
                        "loc:${countdown.location.orEmpty()}|" +
                        "cover:${if (countdown.hasCoverThumbnail) coverThumbnailHash else "none"}$partnerPart"
                }
            }
            val backdropPart = if (backdropMode == HomeWidgetCoordinator.BACKDROP_PHOTO) {
                "photo:$basePhotoHash"
            } else {
                "sky:${projection.themeMode}:${projection.skyPeriod}"
            }
            val drawing = projection.drawing
            val drawingPart = if (!drawingEnabled || !projection.paired || drawing == null) {
                "draw:none"
            } else if (discreet) {
                "draw:discreet|turn:${drawing.isMyTurn}|shape:${drawingShape.storageValue}|pos:${drawingHorizontalOffsetPercent}x$drawingVerticalOffsetPercent|scale:$drawingScalePercent"
            } else {
                "draw:full|id:${drawing.drawingId}|turn:${drawing.isMyTurn}|n:${drawing.turnCount}|" +
                    "note:${drawing.latestNote.orEmpty()}|shape:${drawingShape.storageValue}|" +
                    "pos:${drawingHorizontalOffsetPercent}x$drawingVerticalOffsetPercent|scale:$drawingScalePercent|" +
                    "prev:${if (drawing.hasPreviewImage) drawingPreviewHash else "none"}"
            }
            return "v4|${canvasWidth}x$canvasHeight|lang:${projection.languageCode}|" +
                "shape:${cardShape.storageValue}|pos:${horizontalOffsetPercent}x$offsetPercent|" +
                "scale:$scalePercent|$backdropPart|$cardPart|$drawingPart"
        }
    }

    private val appContext = context.applicationContext
    private val widgetCoordinator = HomeWidgetCoordinator(appContext)

    /**
     * Resolves the physical portrait display size (including system bars) so `FLAG_LOCK`
     * wallpapers match the real lock screen 1:1 without `WallpaperManager` zoom/crop shift,
     * scaling down proportionally when larger than 1440×3200 to cap RAM usage.
     */
    fun targetCanvasSize(): Pair<Int, Int> {
        val raw = resolveRealDisplaySize()
        val rawW = min(raw.first, raw.second).coerceAtLeast(360)
        val rawH = max(raw.first, raw.second).coerceAtLeast(640)
        val maxW = 1440f
        val maxH = 3200f
        val scaleDown = min(1f, min(maxW / rawW.toFloat(), maxH / rawH.toFloat()))
        val w = (rawW * scaleDown).roundToInt().coerceAtLeast(360)
        val h = (rawH * scaleDown).roundToInt().coerceAtLeast(640)
        return w to h
    }

    @Suppress("DEPRECATION")
    private fun resolveRealDisplaySize(): Pair<Int, Int> {
        val wm = appContext.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        if (wm != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bounds = runCatching { wm.maximumWindowMetrics.bounds }.getOrNull()
                if (bounds != null && bounds.width() > 0 && bounds.height() > 0) {
                    return bounds.width() to bounds.height()
                }
            } else {
                val realDm = DisplayMetrics()
                val ok = runCatching { wm.defaultDisplay?.getRealMetrics(realDm) }.isSuccess
                if (ok && realDm.widthPixels > 0 && realDm.heightPixels > 0) {
                    return realDm.widthPixels to realDm.heightPixels
                }
            }
        }
        val dm = appContext.resources.displayMetrics
        return dm.widthPixels.coerceAtLeast(720) to dm.heightPixels.coerceAtLeast(1280)
    }

    fun composeAndApplyIfEnabled(force: Boolean = false): Boolean =
        synchronized(HomeWidgetCoordinator.stateLock) {
            if (!widgetCoordinator.isLockScreenWallpaperEnabled()) {
                return@synchronized false
            }
            val projection = widgetCoordinator.loadProjection()
            val (canvasW, canvasH) = targetCanvasSize()
            val backdropMode = widgetCoordinator.getLockScreenBackdropMode()
            val offsetPctY = widgetCoordinator.getLockScreenOffsetPercent()
            val offsetPctX = widgetCoordinator.getLockScreenHorizontalOffsetPercent()
            val cardShape = widgetCoordinator.getLockScreenCardShape()
            val scalePct = widgetCoordinator.getLockScreenScalePercent()
            val countdownEnabled = widgetCoordinator.isLockCountdownEnabled()
            val drawingEnabled = widgetCoordinator.isLockDrawingEnabled()
            val drawingShape = widgetCoordinator.getLockDrawingShape()
            val drawingScalePct = widgetCoordinator.getLockDrawingScalePercent()
            val drawingOffsetPctX = widgetCoordinator.getLockDrawingHorizontalOffsetPercent()
            val drawingOffsetPctY = widgetCoordinator.getLockDrawingVerticalOffsetPercent()
            val nowMs = System.currentTimeMillis()
            val wallpaperTimeMs = CountdownWidgetFormatter.quantizeWallpaperTimestampMs(
                targetAtEpochMs = projection.countdown?.targetAtEpochMs,
                nowMs = nowMs,
            )

            val fingerprint = computeRenderFingerprint(
                projection = projection,
                canvasWidth = canvasW,
                canvasHeight = canvasH,
                backdropMode = backdropMode,
                offsetPercent = offsetPctY,
                basePhotoHash = widgetCoordinator.getLockScreenBasePhotoHash(),
                coverThumbnailHash = widgetCoordinator.getCoverThumbnailHash(),
                nowMs = wallpaperTimeMs,
                horizontalOffsetPercent = offsetPctX,
                cardShape = cardShape,
                scalePercent = scalePct,
                countdownEnabled = countdownEnabled,
                drawingEnabled = drawingEnabled,
                drawingShape = drawingShape,
                drawingScalePercent = drawingScalePct,
                drawingHorizontalOffsetPercent = drawingOffsetPctX,
                drawingVerticalOffsetPercent = drawingOffsetPctY,
                drawingPreviewHash = widgetCoordinator.getDrawingPreviewHash(),
            )
            if (!force &&
                widgetCoordinator.wasLockScreenWallpaperApplied() &&
                fingerprint == widgetCoordinator.getLastLockScreenWallpaperFingerprint()
            ) {
                return@synchronized false
            }

            val basePhoto: Bitmap? = if (backdropMode == HomeWidgetCoordinator.BACKDROP_PHOTO &&
                widgetCoordinator.hasLockScreenBasePhoto()
            ) {
                runCatching {
                    BitmapFactory.decodeFile(widgetCoordinator.lockBasePhotoFile().absolutePath)
                }.getOrNull()
            } else {
                null
            }

            val discreet = !projection.showFullDetailsOnLockScreen
            val coverBitmap: Bitmap? = if (!discreet &&
                projection.paired &&
                projection.countdown?.hasCoverThumbnail == true
            ) {
                widgetCoordinator.loadCoverThumbnailFile()?.let { f ->
                    runCatching { BitmapFactory.decodeFile(f.absolutePath) }.getOrNull()
                }
            } else {
                null
            }

            val output = Bitmap.createBitmap(canvasW, canvasH, Bitmap.Config.ARGB_8888)
            try {
                val canvas = Canvas(output)
                drawBackdrop(
                    canvas = canvas,
                    width = canvasW,
                    height = canvasH,
                    projection = projection,
                    basePhoto = basePhoto,
                )

                val countdown = projection.countdown
                val phase = countdown?.let {
                    CountdownWidgetFormatter.classifyPhase(it.targetAtEpochMs, wallpaperTimeMs)
                }
                val locCtx = widgetCoordinator.localizedContext(projection.languageCode)
                if (countdownEnabled &&
                    projection.paired &&
                    countdown != null &&
                    phase != CountdownWidgetFormatter.CountdownPhase.EXPIRED
                ) {
                    val bounds = LockScreenLayoutCalculator.computeCardBounds(
                        canvasWidth = canvasW,
                        canvasHeight = canvasH,
                        offsetPercent = offsetPctY,
                        discreet = discreet,
                        horizontalOffsetPercent = offsetPctX,
                        shape = cardShape,
                        scalePercent = scalePct,
                    )
                    cardRenderer.render(
                        canvas = canvas,
                        bounds = bounds,
                        projection = projection,
                        coverBitmap = coverBitmap,
                        localizedCtx = locCtx,
                        nowMs = wallpaperTimeMs,
                    )
                }
                if (drawingEnabled && projection.paired && projection.drawing != null) {
                    val drawingBitmap: Bitmap? = if (!discreet && projection.drawing.hasPreviewImage) {
                        widgetCoordinator.loadDrawingPreviewFile()?.let { f ->
                            runCatching { BitmapFactory.decodeFile(f.absolutePath) }.getOrNull()
                        }
                    } else {
                        null
                    }
                    try {
                        val drawingBounds = LockScreenLayoutCalculator.computeDrawingBounds(
                            canvasWidth = canvasW,
                            canvasHeight = canvasH,
                            offsetPercent = drawingOffsetPctY,
                            discreet = discreet,
                            horizontalOffsetPercent = drawingOffsetPctX,
                            shape = drawingShape,
                            scalePercent = drawingScalePct,
                        )
                        DrawingLockScreenCardRenderer().render(
                            canvas = canvas,
                            bounds = drawingBounds,
                            projection = projection,
                            drawingBitmap = drawingBitmap,
                            localizedCtx = locCtx,
                        )
                    } finally {
                        drawingBitmap?.recycle()
                    }
                }

                // Re-check enabled & paired right before handing pixels to WallpaperManager
                // so a concurrent unpair/clear cannot be overwritten (R5b-02).
                if (!widgetCoordinator.isLockScreenWallpaperEnabled() ||
                    !widgetCoordinator.loadProjection().paired
                ) {
                    return@synchronized false
                }

                val wallpaperManager = WallpaperManager.getInstance(appContext)
                // allowBackup = false prevents WallpaperBackupAgent from backing up
                // the composed lock-screen bitmap (R5b-01, AD-06, G5-06).
                wallpaperManager.setBitmap(output, null, false, WallpaperManager.FLAG_LOCK)
                widgetCoordinator.markLockScreenWallpaperApplied(true)
                widgetCoordinator.setLastLockScreenWallpaperFingerprint(fingerprint)
                return@synchronized true
            } finally {
                coverBitmap?.recycle()
                basePhoto?.recycle()
                output.recycle()
            }
        }

    fun clearLockScreenWallpaper(deleteBasePhoto: Boolean): Boolean =
        synchronized(HomeWidgetCoordinator.stateLock) {
            val wasApplied = widgetCoordinator.wasLockScreenWallpaperApplied()
            widgetCoordinator.setLockScreenWallpaperConfig(
                enabled = false,
                backdropMode = widgetCoordinator.getLockScreenBackdropMode(),
                offsetPercent = widgetCoordinator.getLockScreenOffsetPercent(),
                horizontalOffsetPercent = widgetCoordinator.getLockScreenHorizontalOffsetPercent(),
                cardShape = widgetCoordinator.getLockScreenCardShape(),
                scalePercent = widgetCoordinator.getLockScreenScalePercent(),
            )
            widgetCoordinator.setLastLockScreenWallpaperFingerprint(null)
            var cleared = true
            if (wasApplied) {
                val clearResult = runCatching {
                    WallpaperManager.getInstance(appContext).clear(WallpaperManager.FLAG_LOCK)
                }
                if (clearResult.isSuccess) {
                    widgetCoordinator.markLockScreenWallpaperApplied(false)
                } else {
                    cleared = false
                }
            }
            if (deleteBasePhoto) {
                widgetCoordinator.deleteLockScreenBasePhoto()
            }
            return@synchronized cleared
        }

    private fun drawBackdrop(
        canvas: Canvas,
        width: Int,
        height: Int,
        projection: WidgetProjection,
        basePhoto: Bitmap?,
    ) {
        val w = width.toFloat()
        val h = height.toFloat()
        if (basePhoto != null && basePhoto.width > 0 && basePhoto.height > 0) {
            val scale = max(w / basePhoto.width.toFloat(), h / basePhoto.height.toFloat())
            val scaledW = (basePhoto.width * scale).roundToInt().coerceAtLeast(1)
            val scaledH = (basePhoto.height * scale).roundToInt().coerceAtLeast(1)
            val scaled = Bitmap.createScaledBitmap(basePhoto, scaledW, scaledH, true)
            val left = ((width - scaledW) / 2f)
            val top = ((height - scaledH) / 2f)
            canvas.drawBitmap(scaled, left, top, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
            if (scaled !== basePhoto) {
                scaled.recycle()
            }
            val scrim = Paint().apply {
                shader = LinearGradient(
                    0f,
                    0f,
                    0f,
                    h,
                    intArrayOf(
                        Color.parseColor("#5513091E"),
                        Color.parseColor("#26190F24"),
                        Color.parseColor("#7313091E"),
                    ),
                    floatArrayOf(0f, 0.5f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, w, h, scrim)
            return
        }

        val isLight = projection.themeMode == "light"
        val colors = when (projection.skyPeriod) {
            "day" -> if (isLight) {
                intArrayOf(Color.parseColor("#FAF2EC"), Color.parseColor("#F3DDE7"), Color.parseColor("#E8D6E6"))
            } else {
                intArrayOf(Color.parseColor("#2D3652"), Color.parseColor("#272B47"), Color.parseColor("#1D1B32"))
            }
            "twilight" -> if (isLight) {
                intArrayOf(Color.parseColor("#F3DDE7"), Color.parseColor("#E7C9D8"), Color.parseColor("#D8C1D9"))
            } else {
                intArrayOf(Color.parseColor("#311F3E"), Color.parseColor("#2B1A38"), Color.parseColor("#1A1025"))
            }
            else -> if (isLight) {
                intArrayOf(Color.parseColor("#E5DFEE"), Color.parseColor("#D6CEE3"), Color.parseColor("#CBBFDF"))
            } else {
                intArrayOf(Color.parseColor("#13091E"), Color.parseColor("#190F24"), Color.parseColor("#120B1D"))
            }
        }
        val bgPaint = Paint().apply {
            shader = LinearGradient(0f, 0f, w * 0.25f, h, colors, null, Shader.TileMode.CLAMP)
        }
        canvas.drawRect(0f, 0f, w, h, bgPaint)

        // Subtle ambient Sanctuary rose & lantern glows.
        val roseGlow = Paint().apply {
            shader = RadialGradient(
                w * 0.22f,
                h * 0.20f,
                w * 0.55f,
                Color.parseColor("#26F472B6"),
                Color.TRANSPARENT,
                Shader.TileMode.CLAMP,
            )
        }
        val amberGlow = Paint().apply {
            shader = RadialGradient(
                w * 0.80f,
                h * 0.38f,
                w * 0.45f,
                Color.parseColor("#1AFBBF24"),
                Color.TRANSPARENT,
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRect(0f, 0f, w, h, roseGlow)
        canvas.drawRect(0f, 0f, w, h, amberGlow)
    }
}

/**
 * Renders the Countdown card across all four shapes (`CARD`, `PILL`, `SQUARE`, `CIRCLE`)
 * in both `S-02` discreet mode (default) and full-details opt-in mode (`ADR-0015`).
 */
class CountdownLockScreenCardRenderer : LockScreenCardRenderer {
    override fun render(
        canvas: Canvas,
        bounds: LockScreenLayoutCalculator.CardBounds,
        projection: WidgetProjection,
        coverBitmap: Bitmap?,
        localizedCtx: Context,
        nowMs: Long,
    ) {
        val countdown = projection.countdown ?: return
        val discreet = !projection.showFullDetailsOnLockScreen
        val phase = CountdownWidgetFormatter.classifyPhase(countdown.targetAtEpochMs, nowMs)
        val isCelebratory = phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY
        val compactTime = bounds.shape == LockScreenLayoutCalculator.CardShape.CIRCLE ||
            bounds.shape == LockScreenLayoutCalculator.CardShape.SQUARE
        val remainingText = if (isCelebratory) {
            localizedCtx.getString(R.string.widget_badge_its_time)
        } else {
            CountdownWidgetFormatter.formatRemaining(
                remainingMs = countdown.targetAtEpochMs - nowMs,
                languageCode = projection.languageCode,
                compact = compactTime,
            )
        }

        val cardRect = RectF(bounds.left, bounds.top, bounds.right, bounds.bottom)
        when (bounds.shape) {
            LockScreenLayoutCalculator.CardShape.CARD -> renderWideCard(
                canvas, cardRect, bounds, countdown, coverBitmap, localizedCtx, remainingText, discreet, isCelebratory,
            )
            LockScreenLayoutCalculator.CardShape.CARDLESS -> renderCardless(
                canvas, cardRect, bounds, projection, countdown, localizedCtx, remainingText, discreet, isCelebratory,
            )
            LockScreenLayoutCalculator.CardShape.PILL -> renderPill(
                canvas, cardRect, bounds, countdown, coverBitmap, localizedCtx, remainingText, discreet, isCelebratory,
            )
            LockScreenLayoutCalculator.CardShape.SQUARE -> renderSquare(
                canvas, cardRect, bounds, countdown, coverBitmap, localizedCtx, remainingText, discreet, isCelebratory,
            )
            LockScreenLayoutCalculator.CardShape.CIRCLE -> renderCircle(
                canvas, cardRect, bounds, countdown, coverBitmap, localizedCtx, remainingText, discreet, isCelebratory,
            )
        }
    }

    private fun renderWideCard(
        canvas: Canvas,
        cardRect: RectF,
        bounds: LockScreenLayoutCalculator.CardBounds,
        countdown: CountdownSlotProjection,
        coverBitmap: Bitmap?,
        localizedCtx: Context,
        remainingText: String,
        discreet: Boolean,
        isCelebratory: Boolean,
    ) {
        val radius = bounds.cornerRadius
        val unit = bounds.width / 360f

        if (discreet) {
            drawDiscreetSurface(canvas, cardRect, radius, strokeWidth = 1.5f * unit)
            drawHorizontalRowContent(
                canvas = canvas,
                cardRect = cardRect,
                unit = unit,
                titleText = "✨ ${localizedCtx.getString(R.string.widget_discreet_title)}",
                subtitleText = localizedCtx.getString(R.string.widget_discreet_subtitle),
                remainingText = remainingText,
                isCelebratory = isCelebratory,
                discreet = true,
            )
            return
        }

        drawFullCardBackground(canvas, cardRect, bounds.width, bounds.height, radius, coverBitmap, isCelebratory, unit)

        // Bottom frosted bar.
        val barMargin = 12f * unit
        val barH = 54f * unit
        val barRect = RectF(
            cardRect.left + barMargin,
            cardRect.bottom - barMargin - barH,
            cardRect.right - barMargin,
            cardRect.bottom - barMargin,
        )
        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#E6190F24")
        }
        canvas.drawRoundRect(barRect, 16f * unit, 16f * unit, barPaint)

        val timePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FFF1F2")
            textSize = 12f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val chipW = timePaint.measureText(remainingText) + 20f * unit
        val chipH = 28f * unit
        val chipRect = RectF(
            barRect.right - 10f * unit - chipW,
            barRect.centerY() - chipH / 2f,
            barRect.right - 10f * unit,
            barRect.centerY() + chipH / 2f,
        )
        val chipPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory) "#40FBBF24" else "#26FFAFD3")
        }
        canvas.drawRoundRect(chipRect, 12f * unit, 12f * unit, chipPaint)
        canvas.drawText(
            remainingText,
            chipRect.left + 10f * unit,
            chipRect.centerY() - (timePaint.descent() + timePaint.ascent()) / 2f,
            timePaint,
        )

        val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FFF1F2")
            textSize = 13.5f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory) "#FDE68A" else "#DAC0C9")
            textSize = 11f * unit
        }
        val textLeft = barRect.left + 12f * unit
        val maxW = (chipRect.left - textLeft - 8f * unit).coerceAtLeast(24f)
        val titleLine = TextUtils.ellipsize(
            "${countdown.emoji} ${countdown.title.orEmpty()}".trim(),
            titlePaint,
            maxW,
            TextUtils.TruncateAt.END,
        ).toString()
        val loc = countdown.location?.trim().orEmpty()
        if (loc.isNotEmpty()) {
            canvas.drawText(titleLine, textLeft, barRect.centerY() - 3f * unit, titlePaint)
            val locLine = TextUtils.ellipsize(loc, subPaint, maxW, TextUtils.TruncateAt.END).toString()
            canvas.drawText(locLine, textLeft, barRect.centerY() + 13f * unit, subPaint)
        } else {
            canvas.drawText(
                titleLine,
                textLeft,
                barRect.centerY() - (titlePaint.descent() + titlePaint.ascent()) / 2f,
                titlePaint,
            )
        }
    }

    private fun renderCardless(
        canvas: Canvas,
        cardRect: RectF,
        bounds: LockScreenLayoutCalculator.CardBounds,
        projection: WidgetProjection,
        countdown: CountdownSlotProjection,
        localizedCtx: Context,
        remainingText: String,
        discreet: Boolean,
        isCelebratory: Boolean,
    ) {
        val unit = bounds.width / 360f
        val (selfLabel, partnerLabel) = CountdownWidgetFormatter.resolveCardlessAvatarLabels(
            languageCode = projection.languageCode,
            partnerInitial = projection.partnerInitial,
            discreet = discreet,
        )
        val shadowColor = Color.parseColor("#B313091E")
        val primaryInk = Color.parseColor("#FFF1F2")
        val mutedInk = Color.parseColor("#DAC0C9")
        val partnerInk = Color.parseColor(if (isCelebratory && !discreet) "#FDE68A" else "#FDA4AF")
        val accentInk = Color.parseColor("#FDE68A")

        // Top header line (no surrounding card).
        val headerPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (isCelebratory && !discreet) accentInk else primaryInk
            textSize = 13.5f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setShadowLayer(4f * unit, 0f, 1.5f * unit, shadowColor)
        }
        val headerRaw = when {
            discreet -> "${localizedCtx.getString(R.string.widget_discreet_title)}: $remainingText"
            isCelebratory -> remainingText
            else -> "${localizedCtx.getString(R.string.widget_badge_next_reunion)}: $remainingText"
        }
        val headerLine = TextUtils.ellipsize(
            headerRaw,
            headerPaint,
            (cardRect.width() - 8f * unit).coerceAtLeast(24f),
            TextUtils.TruncateAt.END,
        ).toString()
        val headerBaseline = cardRect.top + 16f * unit
        canvas.drawText(headerLine, cardRect.left + 4f * unit, headerBaseline, headerPaint)

        // Center Heart-Bridge: [Tu] - - - ♥ - - - [A]
        val avatarDiameter = if (discreet) 48f * unit else 56f * unit
        val avatarRadius = avatarDiameter / 2f
        val bridgeCenterY = if (discreet) {
            cardRect.top + cardRect.height() * 0.62f
        } else {
            cardRect.centerY() + 2f * unit
        }
        val sideInset = 12f * unit
        val leftCx = cardRect.left + sideInset + avatarRadius
        val rightCx = cardRect.right - sideInset - avatarRadius

        // Dashed bridge line with center gap for heart.
        val heartGap = 24f * unit
        val midX = (leftCx + rightCx) / 2f
        val lineStart = leftCx + avatarRadius + 10f * unit
        val lineEnd = rightCx - avatarRadius - 10f * unit
        val dashPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f * unit
            color = Color.parseColor(if (isCelebratory && !discreet) "#80FDE68A" else "#73FBCFE8")
            pathEffect = DashPathEffect(floatArrayOf(7f * unit, 6f * unit), 0f)
        }
        if (midX - heartGap > lineStart) {
            canvas.drawLine(lineStart, bridgeCenterY, midX - heartGap, bridgeCenterY, dashPaint)
        }
        if (lineEnd > midX + heartGap) {
            canvas.drawLine(midX + heartGap, bridgeCenterY, lineEnd, bridgeCenterY, dashPaint)
        }

        // Center heart glyph with warm glow.
        val heartPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory && !discreet) "#FBBF24" else "#F472B6")
            textSize = 21f * unit
            textAlign = Paint.Align.CENTER
            setShadowLayer(10f * unit, 0f, 0f, Color.parseColor("#8CF472B6"))
        }
        canvas.drawText(
            "♥",
            midX,
            bridgeCenterY - (heartPaint.descent() + heartPaint.ascent()) / 2f,
            heartPaint,
        )

        // Left & right circular translucent avatar badges.
        val selfFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory && !discreet) "#33FBBF24" else "#24FFF1F2")
        }
        val selfBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.3f * unit
            color = Color.parseColor(if (isCelebratory && !discreet) "#99FDE68A" else "#73FBCFE8")
        }
        val partnerFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory && !discreet) "#33FBBF24" else "#2EFFAFD3")
        }
        val partnerBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.3f * unit
            color = Color.parseColor(if (isCelebratory && !discreet) "#99FDE68A" else "#80FFAFD3")
        }
        canvas.drawCircle(leftCx, bridgeCenterY, avatarRadius, selfFill)
        canvas.drawCircle(leftCx, bridgeCenterY, avatarRadius, selfBorder)
        canvas.drawCircle(rightCx, bridgeCenterY, avatarRadius, partnerFill)
        canvas.drawCircle(rightCx, bridgeCenterY, avatarRadius, partnerBorder)

        val selfTextPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = primaryInk
            textSize = 16.5f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            setShadowLayer(3f * unit, 0f, 1f * unit, shadowColor)
        }
        val partnerTextPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = partnerInk
            textSize = 16.5f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            setShadowLayer(3f * unit, 0f, 1f * unit, shadowColor)
        }
        canvas.drawText(
            selfLabel,
            leftCx,
            bridgeCenterY - (selfTextPaint.descent() + selfTextPaint.ascent()) / 2f,
            selfTextPaint,
        )
        canvas.drawText(
            partnerLabel,
            rightCx,
            bridgeCenterY - (partnerTextPaint.descent() + partnerTextPaint.ascent()) / 2f,
            partnerTextPaint,
        )

        if (discreet) {
            return
        }

        // Bottom subtle event & location caption.
        val captionRaw = buildString {
            append(countdown.emoji)
            val title = countdown.title?.trim().orEmpty()
            val loc = countdown.location?.trim().orEmpty()
            if (title.isNotEmpty()) {
                append(" ")
                append(title)
            }
            if (loc.isNotEmpty()) {
                append(" • ")
                append(loc)
            }
            if (isCelebratory) {
                append(" • ")
                append(localizedCtx.getString(R.string.widget_today_suffix))
            }
        }
        val captionPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (isCelebratory) accentInk else mutedInk
            textSize = 11.5f * unit
            setShadowLayer(3f * unit, 0f, 1f * unit, shadowColor)
        }
        val captionLine = TextUtils.ellipsize(
            captionRaw,
            captionPaint,
            (cardRect.width() - 8f * unit).coerceAtLeast(24f),
            TextUtils.TruncateAt.END,
        ).toString()
        canvas.drawText(captionLine, cardRect.left + 4f * unit, cardRect.bottom - 4f * unit, captionPaint)
    }

    private fun renderPill(
        canvas: Canvas,
        cardRect: RectF,
        bounds: LockScreenLayoutCalculator.CardBounds,
        countdown: CountdownSlotProjection,
        coverBitmap: Bitmap?,
        localizedCtx: Context,
        remainingText: String,
        discreet: Boolean,
        isCelebratory: Boolean,
    ) {
        val radius = bounds.cornerRadius
        val unit = bounds.width / 320f

        if (discreet) {
            drawDiscreetSurface(canvas, cardRect, radius, strokeWidth = 1.4f * unit)
            drawHorizontalRowContent(
                canvas = canvas,
                cardRect = cardRect,
                unit = unit,
                titleText = "✨ ${localizedCtx.getString(R.string.widget_discreet_title)}",
                subtitleText = localizedCtx.getString(R.string.widget_discreet_subtitle),
                remainingText = remainingText,
                isCelebratory = isCelebratory,
                discreet = true,
            )
            return
        }

        drawFullCardBackground(canvas, cardRect, bounds.width, bounds.height, radius, coverBitmap, isCelebratory, unit)
        // Extra readable dark veil across the pill so text stays AA-crisp over photos.
        val veilPath = Path().apply { addRoundRect(cardRect, radius, radius, Path.Direction.CW) }
        val save = canvas.save()
        canvas.clipPath(veilPath)
        canvas.drawRect(cardRect, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#8C190F24") })
        canvas.restoreToCount(save)

        val loc = countdown.location?.trim().orEmpty()
        val sub = loc.ifEmpty {
            if (isCelebratory) localizedCtx.getString(R.string.widget_today_suffix) else ""
        }
        drawHorizontalRowContent(
            canvas = canvas,
            cardRect = cardRect,
            unit = unit,
            titleText = "${countdown.emoji} ${countdown.title.orEmpty()}".trim(),
            subtitleText = sub,
            remainingText = remainingText,
            isCelebratory = isCelebratory,
            discreet = false,
        )
    }

    private fun renderSquare(
        canvas: Canvas,
        cardRect: RectF,
        bounds: LockScreenLayoutCalculator.CardBounds,
        countdown: CountdownSlotProjection,
        coverBitmap: Bitmap?,
        localizedCtx: Context,
        remainingText: String,
        discreet: Boolean,
        isCelebratory: Boolean,
    ) {
        val radius = bounds.cornerRadius
        val unit = bounds.width / 180f

        if (discreet) {
            drawDiscreetSurface(canvas, cardRect, radius, strokeWidth = 1.4f * unit)
            val pad = 16f * unit
            val emojiPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#FFF1F2")
                textSize = 24f * unit
                textAlign = Paint.Align.CENTER
            }
            val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#DAC0C9")
                textSize = 12f * unit
                textAlign = Paint.Align.CENTER
            }
            val timePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#FFF1F2")
                textSize = 15f * unit
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            canvas.drawText("✨", cardRect.centerX(), cardRect.top + 48f * unit, emojiPaint)
            val label = TextUtils.ellipsize(
                localizedCtx.getString(R.string.widget_discreet_title),
                titlePaint,
                (cardRect.width() - pad * 2f).coerceAtLeast(20f),
                TextUtils.TruncateAt.END,
            ).toString()
            canvas.drawText(label, cardRect.centerX(), cardRect.centerY() + 8f * unit, titlePaint)

            val chipH = 30f * unit
            val chipW = min(cardRect.width() - pad * 1.5f, timePaint.measureText(remainingText) + 22f * unit)
            val chipRect = RectF(
                cardRect.centerX() - chipW / 2f,
                cardRect.bottom - pad - chipH,
                cardRect.centerX() + chipW / 2f,
                cardRect.bottom - pad,
            )
            canvas.drawRoundRect(
                chipRect,
                chipH / 2f,
                chipH / 2f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#B3190F24") },
            )
            canvas.drawRoundRect(
                chipRect,
                chipH / 2f,
                chipH / 2f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 1.1f * unit
                    color = Color.parseColor("#38FFAFD3")
                },
            )
            canvas.drawText(
                remainingText,
                chipRect.centerX(),
                chipRect.centerY() - (timePaint.descent() + timePaint.ascent()) / 2f,
                timePaint,
            )
            return
        }

        drawFullCardBackground(canvas, cardRect, bounds.width, bounds.height, radius, coverBitmap, isCelebratory, unit)
        val pad = 14f * unit

        // Top-left circular emoji badge.
        val badgeSize = 36f * unit
        val badgeRect = RectF(cardRect.left + pad, cardRect.top + pad, cardRect.left + pad + badgeSize, cardRect.top + pad + badgeSize)
        canvas.drawOval(
            badgeRect,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor(if (isCelebratory) "#CC6D295B" else "#CC190F24")
            },
        )
        val emojiPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 17f * unit
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText(
            countdown.emoji,
            badgeRect.centerX(),
            badgeRect.centerY() - (emojiPaint.descent() + emojiPaint.ascent()) / 2f,
            emojiPaint,
        )

        // Bottom title + remaining time pill.
        val timePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory) "#FDE68A" else "#FFF1F2")
            textSize = 13.5f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val chipH = 26f * unit
        val chipW = min(cardRect.width() - pad * 2f, timePaint.measureText(remainingText) + 18f * unit)
        val chipRect = RectF(
            cardRect.left + pad,
            cardRect.bottom - pad - chipH,
            cardRect.left + pad + chipW,
            cardRect.bottom - pad,
        )
        canvas.drawRoundRect(
            chipRect,
            chipH / 2f,
            chipH / 2f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor(if (isCelebratory) "#4DFBBF24" else "#CC190F24")
            },
        )
        val clippedTime = TextUtils.ellipsize(
            remainingText,
            timePaint,
            (chipW - 14f * unit).coerceAtLeast(16f),
            TextUtils.TruncateAt.END,
        ).toString()
        canvas.drawText(
            clippedTime,
            chipRect.left + 9f * unit,
            chipRect.centerY() - (timePaint.descent() + timePaint.ascent()) / 2f,
            timePaint,
        )

        val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FFF1F2")
            textSize = 14f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val maxTextW = (cardRect.width() - pad * 2f).coerceAtLeast(24f)
        val titleLine = TextUtils.ellipsize(
            countdown.title.orEmpty().ifEmpty { localizedCtx.getString(R.string.widget_discreet_title) },
            titlePaint,
            maxTextW,
            TextUtils.TruncateAt.END,
        ).toString()
        canvas.drawText(titleLine, cardRect.left + pad, chipRect.top - 9f * unit, titlePaint)
    }

    private fun renderCircle(
        canvas: Canvas,
        cardRect: RectF,
        bounds: LockScreenLayoutCalculator.CardBounds,
        countdown: CountdownSlotProjection,
        coverBitmap: Bitmap?,
        localizedCtx: Context,
        remainingText: String,
        discreet: Boolean,
        isCelebratory: Boolean,
    ) {
        val radius = bounds.cornerRadius
        val unit = bounds.width / 150f

        if (discreet) {
            drawDiscreetSurface(canvas, cardRect, radius, strokeWidth = 1.5f * unit)
        } else {
            drawFullCardBackground(canvas, cardRect, bounds.width, bounds.height, radius, coverBitmap, isCelebratory, unit)
            val circlePath = Path().apply { addOval(cardRect, Path.Direction.CW) }
            val save = canvas.save()
            canvas.clipPath(circlePath)
            canvas.drawRect(cardRect, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#6613091E") })
            canvas.restoreToCount(save)
        }

        val cx = cardRect.centerX()
        val cy = cardRect.centerY()
        val maxW = (cardRect.width() * 0.76f).coerceAtLeast(20f)

        val emojiPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 23f * unit
            textAlign = Paint.Align.CENTER
        }
        val timePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory && !discreet) "#FDE68A" else "#FFF1F2")
            textSize = 16f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }
        val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#DAC0C9")
            textSize = 10.5f * unit
            textAlign = Paint.Align.CENTER
        }

        val icon = if (discreet) "✨" else countdown.emoji
        canvas.drawText(icon, cx, cy - 18f * unit, emojiPaint)

        val timeLine = TextUtils.ellipsize(remainingText, timePaint, maxW, TextUtils.TruncateAt.END).toString()
        canvas.drawText(timeLine, cx, cy + 10f * unit, timePaint)

        val caption = if (discreet) {
            localizedCtx.getString(R.string.widget_unpaired_title)
        } else {
            countdown.title.orEmpty()
        }
        if (caption.isNotEmpty()) {
            val subLine = TextUtils.ellipsize(caption, subPaint, maxW * 0.88f, TextUtils.TruncateAt.END).toString()
            canvas.drawText(subLine, cx, cy + 29f * unit, subPaint)
        }
    }

    private fun drawDiscreetSurface(
        canvas: Canvas,
        cardRect: RectF,
        radius: Float,
        strokeWidth: Float,
    ) {
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#C2251B31")
        }
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            this.strokeWidth = strokeWidth
            color = Color.parseColor("#38FFFFFF")
        }
        canvas.drawRoundRect(cardRect, radius, radius, fillPaint)
        canvas.drawRoundRect(cardRect, radius, radius, borderPaint)
    }

    private fun drawFullCardBackground(
        canvas: Canvas,
        cardRect: RectF,
        width: Float,
        height: Float,
        radius: Float,
        coverBitmap: Bitmap?,
        isCelebratory: Boolean,
        unit: Float,
    ) {
        val clipPath = Path().apply {
            addRoundRect(cardRect, radius, radius, Path.Direction.CW)
        }
        if (coverBitmap != null && coverBitmap.width > 0 && coverBitmap.height > 0) {
            val scale = max(width / coverBitmap.width.toFloat(), height / coverBitmap.height.toFloat())
            val scaledW = (coverBitmap.width * scale).roundToInt().coerceAtLeast(1)
            val scaledH = (coverBitmap.height * scale).roundToInt().coerceAtLeast(1)
            val scaled = Bitmap.createScaledBitmap(coverBitmap, scaledW, scaledH, true)
            val cropX = ((scaledW - width.roundToInt()) / 2).coerceAtLeast(0)
            val cropY = ((scaledH - height.roundToInt()) / 2).coerceAtLeast(0)
            val cropW = width.roundToInt().coerceAtMost(scaledW - cropX).coerceAtLeast(1)
            val cropH = height.roundToInt().coerceAtMost(scaledH - cropY).coerceAtLeast(1)
            val cropped = Bitmap.createBitmap(scaled, cropX, cropY, cropW, cropH)
            val bitmapCanvas = Bitmap.createBitmap(cropW, cropH, Bitmap.Config.ARGB_8888)
            val shaderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = BitmapShader(cropped, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            }
            Canvas(bitmapCanvas).drawRect(0f, 0f, cropW.toFloat(), cropH.toFloat(), shaderPaint)
            val saveCount = canvas.save()
            canvas.clipPath(clipPath)
            canvas.drawBitmap(bitmapCanvas, null, cardRect, Paint(Paint.ANTI_ALIAS_FLAG))
            canvas.restoreToCount(saveCount)
            bitmapCanvas.recycle()
            if (cropped !== scaled) cropped.recycle()
            if (scaled !== coverBitmap) scaled.recycle()
        } else {
            val gradPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    cardRect.left,
                    cardRect.top,
                    cardRect.right,
                    cardRect.bottom,
                    intArrayOf(
                        Color.parseColor("#2B1B3E"),
                        Color.parseColor("#54244E"),
                        Color.parseColor("#1F1330"),
                    ),
                    null,
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRoundRect(cardRect, radius, radius, gradPaint)
        }

        val scrimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f,
                cardRect.top,
                0f,
                cardRect.bottom,
                intArrayOf(
                    Color.parseColor("#5513091E"),
                    Color.parseColor("#26190F24"),
                    Color.parseColor("#E6190F24"),
                ),
                floatArrayOf(0f, 0.4f, 1f),
                Shader.TileMode.CLAMP,
            )
        }
        val saveScrim = canvas.save()
        canvas.clipPath(clipPath)
        canvas.drawRect(cardRect, scrimPaint)
        canvas.restoreToCount(saveScrim)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = (if (isCelebratory) 2.2f else 1.3f) * unit
            color = Color.parseColor(if (isCelebratory) "#CCFBBF24" else "#4DFFAFD3")
        }
        canvas.drawRoundRect(cardRect, radius, radius, borderPaint)
    }

    private fun drawHorizontalRowContent(
        canvas: Canvas,
        cardRect: RectF,
        unit: Float,
        titleText: String,
        subtitleText: String,
        remainingText: String,
        isCelebratory: Boolean,
        discreet: Boolean,
    ) {
        val padH = 18f * unit
        val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FFF1F2")
            textSize = 14.5f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory && !discreet) "#FDE68A" else "#DAC0C9")
            textSize = 11.5f * unit
        }
        val timePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FFF1F2")
            textSize = 13f * unit
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }

        val chipPadH = 11f * unit
        val chipW = min(cardRect.width() * 0.45f, timePaint.measureText(remainingText) + chipPadH * 2f)
        val chipH = min(cardRect.height() * 0.66f, 32f * unit)
        val chipRect = RectF(
            cardRect.right - padH - chipW,
            cardRect.centerY() - chipH / 2f,
            cardRect.right - padH,
            cardRect.centerY() + chipH / 2f,
        )
        val chipPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(if (isCelebratory && !discreet) "#40FBBF24" else "#B3190F24")
        }
        val chipBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.1f * unit
            color = Color.parseColor(if (isCelebratory && !discreet) "#CCFBBF24" else "#33FFAFD3")
        }
        canvas.drawRoundRect(chipRect, chipH / 2f, chipH / 2f, chipPaint)
        canvas.drawRoundRect(chipRect, chipH / 2f, chipH / 2f, chipBorder)
        val clippedTime = TextUtils.ellipsize(
            remainingText,
            timePaint,
            (chipW - chipPadH * 1.4f).coerceAtLeast(16f),
            TextUtils.TruncateAt.END,
        ).toString()
        canvas.drawText(
            clippedTime,
            chipRect.left + chipPadH,
            chipRect.centerY() - (timePaint.descent() + timePaint.ascent()) / 2f,
            timePaint,
        )

        val textStartX = cardRect.left + padH
        val maxTextW = (chipRect.left - textStartX - 10f * unit).coerceAtLeast(24f)
        val title = TextUtils.ellipsize(titleText, titlePaint, maxTextW, TextUtils.TruncateAt.END).toString()
        if (subtitleText.isNotEmpty()) {
            val subtitle = TextUtils.ellipsize(subtitleText, subPaint, maxTextW, TextUtils.TruncateAt.END).toString()
            canvas.drawText(title, textStartX, cardRect.centerY() - 4f * unit, titlePaint)
            canvas.drawText(subtitle, textStartX, cardRect.centerY() + 13f * unit, subPaint)
        } else {
            canvas.drawText(
                title,
                textStartX,
                cardRect.centerY() - (titlePaint.descent() + titlePaint.ascent()) / 2f,
                titlePaint,
            )
        }
    }
}
