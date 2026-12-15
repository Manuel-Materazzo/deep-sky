package com.vectevo.deep_sky.platform.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.vectevo.deep_sky.MainActivity
import com.vectevo.deep_sky.R
import com.vectevo.deep_sky.platform.push.DeepSkyFirebaseMessagingService
import java.io.File
import kotlin.math.max

/**
 * Home Screen & Lock Screen (`home_screen|keyguard`) Countdown AppWidgetProvider
 * (`S5b-AND-01`, `S5b-D01`, `F-13`, `F-06`, `S-02`, `V-06`, `V-07`, `ADR-0015`).
 */
class CountdownWidgetProvider : AppWidgetProvider() {

    companion object {
        const val ACTION_WIDGET_TAP = "com.vectevo.deep_sky.action.WIDGET_TAP"
        private const val CARD_CORNER_RADIUS_DP = 24f

        fun updateAllWidgets(context: Context) {
            val appCtx = context.applicationContext
            val manager = AppWidgetManager.getInstance(appCtx) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(appCtx, CountdownWidgetProvider::class.java))
            if (ids.isEmpty()) {
                return
            }
            val coordinator = HomeWidgetCoordinator(appCtx)
            val projection = coordinator.loadProjection()
            val coverFile = coordinator.loadCoverThumbnailFile()
            val nowMs = System.currentTimeMillis()
            for (appWidgetId in ids) {
                val options = manager.getAppWidgetOptions(appWidgetId)
                val views = buildRemoteViews(
                    context = appCtx,
                    appWidgetId = appWidgetId,
                    options = options,
                    projection = projection,
                    coverFile = coverFile,
                    nowMs = nowMs,
                )
                manager.updateAppWidget(appWidgetId, views)
            }
        }

        private fun buildRemoteViews(
            context: Context,
            appWidgetId: Int,
            options: Bundle?,
            projection: WidgetProjection,
            coverFile: File?,
            nowMs: Long,
        ): RemoteViews {
            val minWidthDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0) ?: 0
            val minHeightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0) ?: 0
            val hostCategory = options?.getInt(
                AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,
                AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN,
            ) ?: AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
            val isKeyguard = (hostCategory and AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD) != 0

            val bucket = CountdownWidgetFormatter.resolveLayoutBucket(minWidthDp, minHeightDp)
            val isLight = projection.themeMode == "light"
            val locCtx = HomeWidgetCoordinator(context).localizedContext(projection.languageCode)

            val countdown = projection.countdown
            val phase = countdown?.let {
                CountdownWidgetFormatter.classifyPhase(it.targetAtEpochMs, nowMs)
            }

            val views = if (!projection.paired || countdown == null || phase == CountdownWidgetFormatter.CountdownPhase.EXPIRED) {
                buildEmptyOrUnpairedViews(
                    context = context,
                    locCtx = locCtx,
                    bucket = bucket,
                    paired = projection.paired,
                    isLight = isLight,
                )
            } else {
                val discreet = CountdownWidgetFormatter.resolveDiscreet(
                    isKeyguard = isKeyguard,
                    discreetHomeWidgets = projection.discreetHomeWidgets,
                    showFullDetailsOnLockScreen = projection.showFullDetailsOnLockScreen,
                )
                if (discreet) {
                    buildDiscreetViews(
                        context = context,
                        locCtx = locCtx,
                        bucket = bucket,
                        projection = projection,
                        countdown = countdown,
                        phase = phase!!,
                        isLight = isLight,
                        nowMs = nowMs,
                    )
                } else {
                    buildFullViews(
                        context = context,
                        locCtx = locCtx,
                        bucket = bucket,
                        projection = projection,
                        countdown = countdown,
                        phase = phase!!,
                        coverFile = coverFile,
                        isLight = isLight,
                        nowMs = nowMs,
                    )
                }
            }

            views.setOnClickPendingIntent(R.id.widget_root, buildLaunchHomePendingIntent(context, appWidgetId))
            return views
        }

        private fun buildEmptyOrUnpairedViews(
            context: Context,
            locCtx: Context,
            bucket: CountdownWidgetFormatter.WidgetLayoutBucket,
            paired: Boolean,
            isLight: Boolean,
        ): RemoteViews {
            val isCompact = bucket == CountdownWidgetFormatter.WidgetLayoutBucket.SQUARE_2X2 ||
                bucket == CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2
            val layoutId = when (bucket) {
                CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4 -> R.layout.widget_countdown_strip_1x4
                CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2 -> R.layout.widget_countdown_compact_1x2
                CountdownWidgetFormatter.WidgetLayoutBucket.SQUARE_2X2 -> R.layout.widget_countdown_empty_2x2
                CountdownWidgetFormatter.WidgetLayoutBucket.WIDE_4X2 -> R.layout.widget_countdown_empty_4x2
            }
            val views = RemoteViews(context.packageName, layoutId)
            val cardBg = if (isLight) R.drawable.bg_widget_card_empty_light else R.drawable.bg_widget_card_empty_dark
            val primaryInk = if (isLight) Color.parseColor("#3D0026") else Color.parseColor("#FFF1F2")
            val mutedInk = if (isLight) Color.parseColor("#624758") else Color.parseColor("#DAC0C9")

            views.setInt(R.id.widget_root, "setBackgroundResource", cardBg)

            if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4) {
                views.setTextViewText(
                    R.id.widget_title,
                    locCtx.getString(if (paired) R.string.widget_empty_title_compact else R.string.widget_unpaired_title),
                )
                views.setTextViewText(
                    R.id.widget_subtitle,
                    locCtx.getString(if (paired) R.string.widget_empty_subtitle_compact else R.string.widget_unpaired_subtitle),
                )
                views.setTextViewText(R.id.widget_remaining, locCtx.getString(R.string.widget_empty_cta))
                views.setTextColor(R.id.widget_title, primaryInk)
                views.setTextColor(R.id.widget_subtitle, mutedInk)
                views.setTextColor(R.id.widget_remaining, primaryInk)
                return views
            }

            if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(if (paired) R.string.widget_empty_cta else R.string.widget_unpaired_title),
                )
                views.setTextViewText(
                    R.id.widget_subtitle,
                    locCtx.getString(if (paired) R.string.widget_empty_title_compact else R.string.widget_unpaired_subtitle),
                )
                views.setTextColor(R.id.widget_remaining, primaryInk)
                views.setTextColor(R.id.widget_subtitle, mutedInk)
                return views
            }

            val iconBoxBg = if (isLight) R.drawable.bg_widget_empty_icon_box_light else R.drawable.bg_widget_empty_icon_box_dark
            val ctaBg = if (isLight) R.drawable.bg_widget_empty_cta_light else R.drawable.bg_widget_empty_cta_dark
            views.setInt(R.id.widget_empty_icon_box, "setBackgroundResource", iconBoxBg)
            views.setInt(R.id.widget_empty_cta, "setBackgroundResource", ctaBg)

            val title = when {
                !paired -> locCtx.getString(R.string.widget_unpaired_title)
                isCompact -> locCtx.getString(R.string.widget_empty_title_compact)
                else -> locCtx.getString(R.string.widget_empty_title)
            }
            val subtitle = when {
                !paired -> locCtx.getString(R.string.widget_unpaired_subtitle)
                isCompact -> locCtx.getString(R.string.widget_empty_subtitle_compact)
                else -> locCtx.getString(R.string.widget_empty_subtitle)
            }
            views.setTextViewText(R.id.widget_empty_title, title)
            views.setTextViewText(R.id.widget_empty_subtitle, subtitle)
            views.setTextColor(R.id.widget_empty_title, primaryInk)
            views.setTextColor(R.id.widget_empty_subtitle, mutedInk)

            if (paired) {
                views.setViewVisibility(R.id.widget_empty_cta, View.VISIBLE)
                views.setTextViewText(R.id.widget_empty_cta_text, locCtx.getString(R.string.widget_empty_cta))
                views.setTextColor(R.id.widget_empty_cta_text, primaryInk)
            } else {
                views.setViewVisibility(R.id.widget_empty_cta, View.GONE)
            }

            if (!isCompact) {
                val pillBg = if (isLight) R.drawable.bg_widget_pill_light else R.drawable.bg_widget_pill_dark
                views.setInt(R.id.widget_top_pill, "setBackgroundResource", pillBg)
                views.setTextViewText(R.id.widget_brand_text, locCtx.getString(R.string.widget_unpaired_title))
                views.setTextColor(R.id.widget_brand_text, primaryInk)
            }
            return views
        }

        private fun buildDiscreetViews(
            context: Context,
            locCtx: Context,
            bucket: CountdownWidgetFormatter.WidgetLayoutBucket,
            projection: WidgetProjection,
            countdown: CountdownSlotProjection,
            phase: CountdownWidgetFormatter.CountdownPhase,
            isLight: Boolean,
            nowMs: Long,
        ): RemoteViews {
            val isCompact = bucket == CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2
            val remainingText = when (phase) {
                CountdownWidgetFormatter.CountdownPhase.CELEBRATORY ->
                    locCtx.getString(R.string.widget_badge_its_time)
                else -> CountdownWidgetFormatter.formatRemaining(
                    remainingMs = countdown.targetAtEpochMs - nowMs,
                    languageCode = projection.languageCode,
                    compact = isCompact,
                )
            }
            val layoutId = when (bucket) {
                CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4 -> R.layout.widget_countdown_strip_1x4
                CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2 -> R.layout.widget_countdown_compact_1x2
                CountdownWidgetFormatter.WidgetLayoutBucket.SQUARE_2X2 -> R.layout.widget_countdown_discreet_2x2
                CountdownWidgetFormatter.WidgetLayoutBucket.WIDE_4X2 -> R.layout.widget_countdown_discreet_4x2
            }
            val views = RemoteViews(context.packageName, layoutId)
            val cardBg = if (isLight) R.drawable.bg_widget_card_discreet_light else R.drawable.bg_widget_card_discreet_dark
            val primaryInk = if (isLight) Color.parseColor("#3D0026") else Color.parseColor("#FFF1F2")
            val mutedInk = if (isLight) Color.parseColor("#624758") else Color.parseColor("#DAC0C9")

            views.setInt(R.id.widget_root, "setBackgroundResource", cardBg)
            views.setTextViewText(R.id.widget_remaining, remainingText)
            views.setTextColor(R.id.widget_remaining, primaryInk)

            if (isCompact) {
                views.setTextViewText(R.id.widget_subtitle, locCtx.getString(R.string.widget_unpaired_title))
                views.setTextColor(R.id.widget_subtitle, mutedInk)
                return views
            }

            views.setTextViewText(R.id.widget_title, locCtx.getString(R.string.widget_discreet_title))
            views.setTextColor(R.id.widget_title, primaryInk)
            views.setTextViewText(R.id.widget_subtitle, locCtx.getString(R.string.widget_discreet_subtitle))
            views.setTextColor(R.id.widget_subtitle, mutedInk)

            val pillBg = if (isLight) R.drawable.bg_widget_pill_light else R.drawable.bg_widget_pill_dark
            if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.WIDE_4X2) {
                val innerBg = if (isLight) R.drawable.bg_widget_discreet_inner_light else R.drawable.bg_widget_discreet_inner_dark
                views.setInt(R.id.widget_discreet_badge, "setBackgroundResource", pillBg)
                views.setInt(R.id.widget_discreet_inner, "setBackgroundResource", innerBg)
                views.setInt(R.id.widget_timer_chip, "setBackgroundResource", pillBg)
                views.setTextViewText(R.id.widget_brand_text, locCtx.getString(R.string.widget_unpaired_title))
                views.setTextColor(R.id.widget_brand_text, mutedInk)
            } else if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.SQUARE_2X2) {
                views.setTextViewText(R.id.widget_brand_text, locCtx.getString(R.string.widget_unpaired_title))
                views.setTextColor(R.id.widget_brand_text, mutedInk)
            } else if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4) {
                views.setInt(R.id.widget_timer_chip, "setBackgroundResource", pillBg)
                val iconBoxBg = if (isLight) R.drawable.bg_widget_empty_icon_box_light else R.drawable.bg_widget_empty_icon_box_dark
                views.setInt(R.id.widget_icon_box, "setBackgroundResource", iconBoxBg)
            }
            return views
        }

        private fun buildFullViews(
            context: Context,
            locCtx: Context,
            bucket: CountdownWidgetFormatter.WidgetLayoutBucket,
            projection: WidgetProjection,
            countdown: CountdownSlotProjection,
            phase: CountdownWidgetFormatter.CountdownPhase,
            coverFile: File?,
            isLight: Boolean,
            nowMs: Long,
        ): RemoteViews {
            val isCelebratory = phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY
            val remainingText = when {
                isCelebratory -> locCtx.getString(R.string.widget_badge_its_time)
                else -> CountdownWidgetFormatter.formatRemaining(
                    remainingMs = countdown.targetAtEpochMs - nowMs,
                    languageCode = projection.languageCode,
                    compact = bucket == CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2,
                )
            }

            if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4) {
                val views = RemoteViews(context.packageName, R.layout.widget_countdown_strip_1x4)
                val cardBg = if (isCelebratory) {
                    if (isLight) R.drawable.bg_widget_card_celebratory_light else R.drawable.bg_widget_card_celebratory_dark
                } else {
                    if (isLight) R.drawable.bg_widget_card_light else R.drawable.bg_widget_card_dark
                }
                val primaryInk = if (isLight) Color.parseColor("#3D0026") else Color.parseColor("#FFF1F2")
                val mutedInk = if (isLight) Color.parseColor("#624758") else Color.parseColor("#DAC0C9")
                views.setInt(R.id.widget_root, "setBackgroundResource", cardBg)
                views.setTextViewText(R.id.widget_title, "${countdown.emoji} ${countdown.title.orEmpty()}".trim())
                views.setTextColor(R.id.widget_title, primaryInk)
                val subtitle = countdown.location?.takeIf { it.isNotBlank() }
                    ?: if (isCelebratory) locCtx.getString(R.string.widget_today_suffix) else locCtx.getString(R.string.widget_badge_next_reunion)
                views.setTextViewText(R.id.widget_subtitle, subtitle)
                views.setTextColor(R.id.widget_subtitle, mutedInk)
                views.setTextViewText(R.id.widget_remaining, remainingText)
                views.setTextColor(R.id.widget_remaining, primaryInk)
                return views
            }

            if (bucket == CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2) {
                val views = RemoteViews(context.packageName, R.layout.widget_countdown_compact_1x2)
                val cardBg = if (isCelebratory) {
                    if (isLight) R.drawable.bg_widget_card_celebratory_light else R.drawable.bg_widget_card_celebratory_dark
                } else {
                    if (isLight) R.drawable.bg_widget_card_light else R.drawable.bg_widget_card_dark
                }
                val primaryInk = if (isLight) Color.parseColor("#3D0026") else Color.parseColor("#FFF1F2")
                val mutedInk = if (isLight) Color.parseColor("#624758") else Color.parseColor("#DAC0C9")
                views.setInt(R.id.widget_root, "setBackgroundResource", cardBg)
                views.setTextViewText(R.id.widget_remaining, remainingText)
                views.setTextColor(R.id.widget_remaining, primaryInk)
                views.setTextViewText(
                    R.id.widget_subtitle,
                    "${countdown.emoji} ${countdown.title.orEmpty()}".trim(),
                )
                views.setTextColor(R.id.widget_subtitle, mutedInk)
                return views
            }

            val isWide = bucket == CountdownWidgetFormatter.WidgetLayoutBucket.WIDE_4X2
            val layoutId = if (isWide) R.layout.widget_countdown_4x2 else R.layout.widget_countdown_2x2
            val views = RemoteViews(context.packageName, layoutId)

            val cardBg = if (isCelebratory) {
                R.drawable.bg_widget_card_celebratory_dark
            } else {
                R.drawable.bg_widget_card_dark
            }
            views.setInt(R.id.widget_root, "setBackgroundResource", cardBg)

            val targetW = if (isWide) 480 else 320
            val targetH = if (isWide) 270 else 320
            val radiusPx = CARD_CORNER_RADIUS_DP * context.resources.displayMetrics.density
            val roundedBg = renderRoundedCardBackdropBitmap(
                coverFile = if (countdown.hasCoverThumbnail) coverFile else null,
                width = targetW,
                height = targetH,
                cornerRadiusPx = radiusPx.coerceAtMost(targetH * 0.22f),
                isCelebratory = isCelebratory,
            )
            views.setImageViewBitmap(R.id.widget_bg_image, roundedBg)

            val badgeText = if (isCelebratory) {
                locCtx.getString(R.string.widget_badge_its_time)
            } else {
                locCtx.getString(R.string.widget_badge_next_reunion)
            }
            views.setTextViewText(R.id.widget_top_pill_text, badgeText)

            if (isCelebratory) {
                views.setInt(R.id.widget_top_pill, "setBackgroundResource", R.drawable.bg_widget_pill_celebratory)
                views.setImageViewResource(R.id.widget_top_pill_icon, R.drawable.ic_widget_celebration)
                views.setTextColor(R.id.widget_top_pill_text, Color.parseColor("#261A00"))
            } else {
                views.setInt(R.id.widget_top_pill, "setBackgroundResource", R.drawable.bg_widget_pill_dark)
                views.setImageViewResource(R.id.widget_top_pill_icon, R.drawable.ic_widget_heart)
                views.setTextColor(R.id.widget_top_pill_text, Color.parseColor("#FFF1F2"))
            }

            if (isWide) {
                val barBg = if (isCelebratory) R.drawable.bg_widget_bottom_bar_celebratory else R.drawable.bg_widget_bottom_bar_dark
                val chipBg = if (isCelebratory) R.drawable.bg_widget_timer_chip_celebratory else R.drawable.bg_widget_timer_chip_dark
                views.setInt(R.id.widget_bottom_bar, "setBackgroundResource", barBg)
                views.setInt(R.id.widget_timer_chip, "setBackgroundResource", chipBg)
            } else {
                val circleBg = if (isCelebratory) R.drawable.bg_widget_circle_badge_celebratory else R.drawable.bg_widget_circle_badge_dark
                views.setInt(R.id.widget_emoji_circle, "setBackgroundResource", circleBg)
            }

            views.setTextViewText(R.id.widget_emoji, countdown.emoji)
            views.setTextViewText(R.id.widget_title, countdown.title.orEmpty())
            val locationText = buildString {
                val loc = countdown.location?.trim().orEmpty()
                if (loc.isNotEmpty()) {
                    append(loc)
                }
                if (isCelebratory) {
                    if (isNotEmpty()) append(" • ")
                    append(locCtx.getString(R.string.widget_today_suffix))
                }
            }
            if (locationText.isNotEmpty()) {
                views.setViewVisibility(R.id.widget_location, View.VISIBLE)
                views.setTextViewText(R.id.widget_location, locationText)
                views.setTextColor(
                    R.id.widget_location,
                    if (isCelebratory) Color.parseColor("#FDE68A") else Color.parseColor("#DAC0C9"),
                )
            } else {
                views.setViewVisibility(R.id.widget_location, View.GONE)
            }
            views.setTextViewText(R.id.widget_remaining, remainingText)
            return views
        }

        /**
         * Renders the cover photo (or twilight-blush gradient fallback) into a compact rounded-corner
         * bitmap (`<= ~518 KB`) so RemoteViews corners stay crisp on API 26–36 without Binder IPC overflow.
         */
        private fun renderRoundedCardBackdropBitmap(
            coverFile: File?,
            width: Int,
            height: Int,
            cornerRadiusPx: Float,
            isCelebratory: Boolean,
        ): Bitmap {
            val sourceBitmap: Bitmap? = coverFile?.let { file ->
                runCatching { BitmapFactory.decodeFile(file.absolutePath) }.getOrNull()
            }
            val output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(output)
            val destRect = RectF(0f, 0f, width.toFloat(), height.toFloat())

            if (sourceBitmap != null && sourceBitmap.width > 0 && sourceBitmap.height > 0) {
                val scale = max(
                    width.toFloat() / sourceBitmap.width.toFloat(),
                    height.toFloat() / sourceBitmap.height.toFloat(),
                )
                val scaledW = (sourceBitmap.width * scale).toInt().coerceAtLeast(1)
                val scaledH = (sourceBitmap.height * scale).toInt().coerceAtLeast(1)
                val scaled = Bitmap.createScaledBitmap(sourceBitmap, scaledW, scaledH, true)
                val cropX = ((scaledW - width) / 2).coerceAtLeast(0)
                val cropY = ((scaledH - height) / 2).coerceAtLeast(0)
                val cropped = Bitmap.createBitmap(scaled, cropX, cropY, width, height)
                val shaderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = BitmapShader(cropped, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
                }
                canvas.drawRoundRect(destRect, cornerRadiusPx, cornerRadiusPx, shaderPaint)
                if (cropped !== scaled) cropped.recycle()
                if (scaled !== sourceBitmap) scaled.recycle()
                sourceBitmap.recycle()
            } else {
                val gradientColors = if (isCelebratory) {
                    intArrayOf(
                        Color.parseColor("#3B214E"),
                        Color.parseColor("#6D295B"),
                        Color.parseColor("#351D3D"),
                    )
                } else {
                    intArrayOf(
                        Color.parseColor("#2B1B3E"),
                        Color.parseColor("#54244E"),
                        Color.parseColor("#1F1330"),
                    )
                }
                val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f,
                        0f,
                        width.toFloat(),
                        height.toFloat(),
                        gradientColors,
                        null,
                        Shader.TileMode.CLAMP,
                    )
                }
                canvas.drawRoundRect(destRect, cornerRadiusPx, cornerRadiusPx, paint)
            }
            return output
        }

        private fun buildLaunchHomePendingIntent(context: Context, appWidgetId: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_WIDGET_TAP
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(DeepSkyFirebaseMessagingService.EXTRA_NOTIFICATION_ROUTE, "home")
            }
            return PendingIntent.getActivity(
                context,
                71000 + (appWidgetId and 0x7FFF),
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        updateAllWidgets(context)
        HomeWidgetCoordinator(context).scheduleNextTickIfNeeded()
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateAllWidgets(context)
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        HomeWidgetCoordinator(context).scheduleNextTickIfNeeded()
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        val coordinator = HomeWidgetCoordinator(context)
        if (!coordinator.needsBackgroundRefresh()) {
            coordinator.cancelTickAlarm()
        }
    }
}
