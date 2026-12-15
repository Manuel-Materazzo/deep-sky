package com.vectevo.deep_sky.platform.widget

import android.app.WallpaperManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import com.vectevo.deep_sky.R
import kotlin.math.max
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
        ): String {
            val discreet = !projection.showFullDetailsOnLockScreen
            val countdown = projection.countdown
            val phase = countdown?.let {
                CountdownWidgetFormatter.classifyPhase(it.targetAtEpochMs, nowMs)
            }
            val visibleCard = projection.paired &&
                countdown != null &&
                phase != null &&
                phase != CountdownWidgetFormatter.CountdownPhase.EXPIRED

            val cardPart = if (!visibleCard) {
                "card:none"
            } else {
                val timePart = if (phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY) {
                    "celebratory"
                } else {
                    CountdownWidgetFormatter.formatRemaining(
                        remainingMs = countdown.targetAtEpochMs - nowMs,
                        languageCode = projection.languageCode,
                        compact = false,
                    )
                }
                if (discreet) {
                    "card:discreet|phase:${phase.name}|time:$timePart"
                } else {
                    "card:full|id:${countdown.countdownId}|phase:${phase.name}|time:$timePart|" +
                        "emoji:${countdown.emoji}|title:${countdown.title.orEmpty()}|" +
                        "loc:${countdown.location.orEmpty()}|" +
                        "cover:${if (countdown.hasCoverThumbnail) coverThumbnailHash else "none"}"
                }
            }
            val backdropPart = if (backdropMode == HomeWidgetCoordinator.BACKDROP_PHOTO) {
                "photo:$basePhotoHash"
            } else {
                "sky:${projection.themeMode}:${projection.skyPeriod}"
            }
            return "v1|${canvasWidth}x$canvasHeight|lang:${projection.languageCode}|" +
                "offset:$offsetPercent|$backdropPart|$cardPart"
        }
    }

    private val appContext = context.applicationContext
    private val widgetCoordinator = HomeWidgetCoordinator(appContext)

    fun targetCanvasSize(): Pair<Int, Int> {
        val dm = appContext.resources.displayMetrics
        val w = dm.widthPixels.coerceIn(720, 1440)
        val h = dm.heightPixels.coerceIn(1280, 3200)
        return w to h
    }

    fun composeAndApplyIfEnabled(force: Boolean = false): Boolean {
        if (!widgetCoordinator.isLockScreenWallpaperEnabled()) {
            return false
        }
        val projection = widgetCoordinator.loadProjection()
        val (canvasW, canvasH) = targetCanvasSize()
        val backdropMode = widgetCoordinator.getLockScreenBackdropMode()
        val offsetPct = widgetCoordinator.getLockScreenOffsetPercent()
        val nowMs = System.currentTimeMillis()

        val fingerprint = computeRenderFingerprint(
            projection = projection,
            canvasWidth = canvasW,
            canvasHeight = canvasH,
            backdropMode = backdropMode,
            offsetPercent = offsetPct,
            basePhotoHash = widgetCoordinator.getLockScreenBasePhotoHash(),
            coverThumbnailHash = widgetCoordinator.getCoverThumbnailHash(),
            nowMs = nowMs,
        )
        if (!force &&
            widgetCoordinator.wasLockScreenWallpaperApplied() &&
            fingerprint == widgetCoordinator.getLastLockScreenWallpaperFingerprint()
        ) {
            return false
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
                CountdownWidgetFormatter.classifyPhase(it.targetAtEpochMs, nowMs)
            }
            if (projection.paired &&
                countdown != null &&
                phase != CountdownWidgetFormatter.CountdownPhase.EXPIRED
            ) {
                val bounds = LockScreenLayoutCalculator.computeCardBounds(
                    canvasWidth = canvasW,
                    canvasHeight = canvasH,
                    offsetPercent = offsetPct,
                    discreet = discreet,
                )
                val locCtx = widgetCoordinator.localizedContext(projection.languageCode)
                cardRenderer.render(
                    canvas = canvas,
                    bounds = bounds,
                    projection = projection,
                    coverBitmap = coverBitmap,
                    localizedCtx = locCtx,
                    nowMs = nowMs,
                )
            }

            val wallpaperManager = WallpaperManager.getInstance(appContext)
            wallpaperManager.setBitmap(output, null, true, WallpaperManager.FLAG_LOCK)
            widgetCoordinator.markLockScreenWallpaperApplied(true)
            widgetCoordinator.setLastLockScreenWallpaperFingerprint(fingerprint)
            return true
        } finally {
            coverBitmap?.recycle()
            basePhoto?.recycle()
            output.recycle()
        }
    }

    fun clearLockScreenWallpaper(deleteBasePhoto: Boolean) {
        val wasApplied = widgetCoordinator.wasLockScreenWallpaperApplied()
        widgetCoordinator.setLockScreenWallpaperConfig(
            enabled = false,
            backdropMode = widgetCoordinator.getLockScreenBackdropMode(),
            offsetPercent = widgetCoordinator.getLockScreenOffsetPercent(),
        )
        widgetCoordinator.setLastLockScreenWallpaperFingerprint(null)
        if (wasApplied) {
            runCatching {
                WallpaperManager.getInstance(appContext).clear(WallpaperManager.FLAG_LOCK)
            }
            widgetCoordinator.markLockScreenWallpaperApplied(false)
        }
        if (deleteBasePhoto) {
            widgetCoordinator.deleteLockScreenBasePhoto()
        }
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
 * Renders the Countdown card (`S-02` discreet pill by default, or full card if opted in)
 * onto the `FLAG_LOCK` wallpaper canvas (`ADR-0015`).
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
        val remainingText = if (isCelebratory) {
            localizedCtx.getString(R.string.widget_badge_its_time)
        } else {
            CountdownWidgetFormatter.formatRemaining(
                remainingMs = countdown.targetAtEpochMs - nowMs,
                languageCode = projection.languageCode,
                compact = false,
            )
        }

        val cardRect = RectF(bounds.left, bounds.top, bounds.right, bounds.bottom)
        val radius = bounds.cornerRadius
        val unit = bounds.width / 360f

        if (discreet) {
            val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#B8251B31")
            }
            val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.5f * unit
                color = Color.parseColor("#33FFFFFF")
            }
            canvas.drawRoundRect(cardRect, radius, radius, fillPaint)
            canvas.drawRoundRect(cardRect, radius, radius, borderPaint)

            val padH = 18f * unit
            val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#FFF1F2")
                textSize = 15f * unit
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            }
            val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#DAC0C9")
                textSize = 12f * unit
            }
            val timePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#FFF1F2")
                textSize = 14f * unit
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            }

            val chipTextWidth = timePaint.measureText(remainingText)
            val chipPadH = 12f * unit
            val chipW = chipTextWidth + chipPadH * 2f
            val chipH = 34f * unit
            val chipRect = RectF(
                cardRect.right - padH - chipW,
                cardRect.centerY() - chipH / 2f,
                cardRect.right - padH,
                cardRect.centerY() + chipH / 2f,
            )
            val chipPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#B3190F24")
            }
            val chipBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.2f * unit
                color = Color.parseColor("#33FFAFD3")
            }
            canvas.drawRoundRect(chipRect, chipH / 2f, chipH / 2f, chipPaint)
            canvas.drawRoundRect(chipRect, chipH / 2f, chipH / 2f, chipBorder)
            canvas.drawText(
                remainingText,
                chipRect.left + chipPadH,
                chipRect.centerY() - (timePaint.descent() + timePaint.ascent()) / 2f,
                timePaint,
            )

            val textStartX = cardRect.left + padH
            val maxTextW = (chipRect.left - textStartX - 12f * unit).coerceAtLeast(40f)
            val title = TextUtils.ellipsize(
                "✨ ${localizedCtx.getString(R.string.widget_discreet_title)}",
                titlePaint,
                maxTextW,
                TextUtils.TruncateAt.END,
            ).toString()
            val subtitle = TextUtils.ellipsize(
                localizedCtx.getString(R.string.widget_discreet_subtitle),
                subPaint,
                maxTextW,
                TextUtils.TruncateAt.END,
            ).toString()
            canvas.drawText(title, textStartX, cardRect.centerY() - 5f * unit, titlePaint)
            canvas.drawText(subtitle, textStartX, cardRect.centerY() + 14f * unit, subPaint)
            return
        }

        // Full details opt-in card.
        if (coverBitmap != null && coverBitmap.width > 0 && coverBitmap.height > 0) {
            val scale = max(
                bounds.width / coverBitmap.width.toFloat(),
                bounds.height / coverBitmap.height.toFloat(),
            )
            val scaledW = (coverBitmap.width * scale).roundToInt().coerceAtLeast(1)
            val scaledH = (coverBitmap.height * scale).roundToInt().coerceAtLeast(1)
            val scaled = Bitmap.createScaledBitmap(coverBitmap, scaledW, scaledH, true)
            val cropX = ((scaledW - bounds.width.roundToInt()) / 2).coerceAtLeast(0)
            val cropY = ((scaledH - bounds.height.roundToInt()) / 2).coerceAtLeast(0)
            val cropW = bounds.width.roundToInt().coerceAtMost(scaledW - cropX).coerceAtLeast(1)
            val cropH = bounds.height.roundToInt().coerceAtMost(scaledH - cropY).coerceAtLeast(1)
            val cropped = Bitmap.createBitmap(scaled, cropX, cropY, cropW, cropH)
            val bitmapCanvas = Bitmap.createBitmap(cropW, cropH, Bitmap.Config.ARGB_8888)
            val shaderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = BitmapShader(cropped, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            }
            val localCanvas = Canvas(bitmapCanvas)
            localCanvas.drawRect(0f, 0f, cropW.toFloat(), cropH.toFloat(), shaderPaint)
            val saveCount = canvas.save()
            val path = android.graphics.Path().apply {
                addRoundRect(cardRect, radius, radius, android.graphics.Path.Direction.CW)
            }
            canvas.clipPath(path)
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
        canvas.clipPath(
            android.graphics.Path().apply {
                addRoundRect(cardRect, radius, radius, android.graphics.Path.Direction.CW)
            },
        )
        canvas.drawRect(cardRect, scrimPaint)
        canvas.restoreToCount(saveScrim)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = (if (isCelebratory) 2.2f else 1.3f) * unit
            color = Color.parseColor(if (isCelebratory) "#CCFBBF24" else "#4DFFAFD3")
        }
        canvas.drawRoundRect(cardRect, radius, radius, borderPaint)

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
        val maxW = (chipRect.left - textLeft - 8f * unit).coerceAtLeast(40f)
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
}
