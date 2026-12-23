package com.vectevo.deep_sky.platform.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.view.View
import android.widget.RemoteViews
import com.vectevo.deep_sky.MainActivity
import com.vectevo.deep_sky.R
import com.vectevo.deep_sky.platform.push.DeepSkyFirebaseMessagingService

/**
 * Slim cardless floating Countdown AppWidgetProvider (`home_screen|keyguard`)
 * implementing `docs/design/S3-5b/widget-cardless` (`S5b-D01`, `F-13`, `F-06`,
 * `S-02`, `V-06`, `V-07`, `N-07`, `ADR-0015`).
 *
 * Defaults to a slim `1×4` strip with zero surrounding card and adapts across
 * `1×4`, `4×2`, `2×2`, and `1×2` sizes while honoring `S-02` discreet defaults.
 */
class CountdownCardlessWidgetProvider : AppWidgetProvider() {

    companion object {
        fun updateAllWidgets(context: Context) {
            val appCtx = context.applicationContext
            val manager = AppWidgetManager.getInstance(appCtx) ?: return
            val ids = manager.getAppWidgetIds(
                ComponentName(appCtx, CountdownCardlessWidgetProvider::class.java),
            )
            if (ids.isEmpty()) {
                return
            }
            val coordinator = HomeWidgetCoordinator(appCtx)
            val projection = coordinator.loadProjection()
            val nowMs = System.currentTimeMillis()
            for (appWidgetId in ids) {
                val options = manager.getAppWidgetOptions(appWidgetId)
                val views = buildRemoteViews(
                    context = appCtx,
                    appWidgetId = appWidgetId,
                    options = options,
                    projection = projection,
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
            nowMs: Long,
        ): RemoteViews {
            val minWidthDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0) ?: 0
            val minHeightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0) ?: 0
            val hostCategory = options?.getInt(
                AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,
                AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN,
            ) ?: AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
            val isKeyguard = (hostCategory and AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD) != 0

            val bucket = CountdownWidgetFormatter.resolveLayoutBucket(
                minWidthDp = minWidthDp,
                minHeightDp = minHeightDp,
                defaultShort = true,
            )
            val isLight = projection.themeMode == "light"
            val locCtx = HomeWidgetCoordinator(context).localizedContext(projection.languageCode)

            val countdown = projection.countdown
            val phase = countdown?.let {
                CountdownWidgetFormatter.classifyPhase(it.targetAtEpochMs, nowMs)
            }
            val hasActive = projection.paired &&
                countdown != null &&
                phase != null &&
                phase != CountdownWidgetFormatter.CountdownPhase.EXPIRED

            val discreet = if (hasActive) {
                CountdownWidgetFormatter.resolveDiscreet(
                    isKeyguard = isKeyguard,
                    discreetHomeWidgets = projection.discreetHomeWidgets,
                    showFullDetailsOnLockScreen = projection.showFullDetailsOnLockScreen,
                )
            } else {
                true
            }
            val isCelebratory = hasActive &&
                !discreet &&
                phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY

            val views = when (bucket) {
                CountdownWidgetFormatter.WidgetLayoutBucket.WIDE_4X2 -> buildWide4x2(
                    context = context,
                    locCtx = locCtx,
                    projection = projection,
                    countdown = if (hasActive) countdown else null,
                    phase = if (hasActive) phase else null,
                    discreet = discreet,
                    isCelebratory = isCelebratory,
                    isLight = isLight,
                    nowMs = nowMs,
                )
                CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4 -> buildStrip1x4(
                    context = context,
                    locCtx = locCtx,
                    projection = projection,
                    countdown = if (hasActive) countdown else null,
                    phase = if (hasActive) phase else null,
                    discreet = discreet,
                    isCelebratory = isCelebratory,
                    isLight = isLight,
                    nowMs = nowMs,
                )
                CountdownWidgetFormatter.WidgetLayoutBucket.SQUARE_2X2 -> buildSquare2x2(
                    context = context,
                    locCtx = locCtx,
                    projection = projection,
                    countdown = if (hasActive) countdown else null,
                    phase = if (hasActive) phase else null,
                    discreet = discreet,
                    isCelebratory = isCelebratory,
                    isLight = isLight,
                    nowMs = nowMs,
                )
                CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2 -> buildCompact1x2(
                    context = context,
                    locCtx = locCtx,
                    projection = projection,
                    countdown = if (hasActive) countdown else null,
                    phase = if (hasActive) phase else null,
                    discreet = discreet,
                    isCelebratory = isCelebratory,
                    isLight = isLight,
                    nowMs = nowMs,
                )
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                buildLaunchHomePendingIntent(context, appWidgetId),
            )
            return views
        }

        private fun buildWide4x2(
            context: Context,
            locCtx: Context,
            projection: WidgetProjection,
            countdown: CountdownSlotProjection?,
            phase: CountdownWidgetFormatter.CountdownPhase?,
            discreet: Boolean,
            isCelebratory: Boolean,
            isLight: Boolean,
            nowMs: Long,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_countdown_cardless_4x2)
            val palette = CardlessPalette.of(isLight = isLight, isCelebratory = isCelebratory)
            val (selfLabel, partnerLabel) = CountdownWidgetFormatter.resolveCardlessAvatarLabels(
                languageCode = projection.languageCode,
                partnerInitial = projection.partnerInitial,
                discreet = discreet || !projection.paired,
            )

            applyBridgeStyling(
                views = views,
                selfLabel = selfLabel,
                partnerLabel = partnerLabel,
                palette = palette,
                isLight = isLight,
                isCelebratory = isCelebratory,
                hasDashLine = true,
                useShortDash = false,
                useDoubleHeart = true,
            )

            if (!projection.paired) {
                views.setTextViewText(
                    R.id.widget_header_line,
                    locCtx.getString(R.string.widget_unpaired_title),
                )
                views.setTextColor(R.id.widget_header_line, palette.primaryInk)
                views.setViewVisibility(R.id.widget_emoji, View.GONE)
                views.setTextViewText(
                    R.id.widget_caption,
                    locCtx.getString(R.string.widget_unpaired_subtitle),
                )
                views.setTextColor(R.id.widget_caption, palette.mutedInk)
                return views
            }

            if (countdown == null || phase == null) {
                views.setTextViewText(
                    R.id.widget_header_line,
                    locCtx.getString(R.string.widget_empty_title),
                )
                views.setTextColor(R.id.widget_header_line, palette.primaryInk)
                views.setViewVisibility(R.id.widget_emoji, View.VISIBLE)
                views.setTextViewText(R.id.widget_emoji, "✨")
                views.setTextViewText(
                    R.id.widget_caption,
                    locCtx.getString(R.string.widget_empty_subtitle),
                )
                views.setTextColor(R.id.widget_caption, palette.mutedInk)
                return views
            }

            val remainingText = formatPhaseRemaining(
                countdown = countdown,
                phase = phase,
                languageCode = projection.languageCode,
                locCtx = locCtx,
                nowMs = nowMs,
                compact = false,
            )

            if (discreet) {
                val prefix = "${locCtx.getString(R.string.widget_discreet_title)}: "
                views.setTextViewText(
                    R.id.widget_header_line,
                    buildPrefixAndBoldValue(prefix, remainingText),
                )
                views.setTextColor(R.id.widget_header_line, palette.primaryInk)
                views.setViewVisibility(R.id.widget_emoji, View.VISIBLE)
                views.setTextViewText(R.id.widget_emoji, "✨")
                views.setTextViewText(
                    R.id.widget_caption,
                    locCtx.getString(R.string.widget_discreet_subtitle),
                )
                views.setTextColor(R.id.widget_caption, palette.mutedInk)
                return views
            }

            if (isCelebratory) {
                views.setTextViewText(
                    R.id.widget_header_line,
                    buildPrefixAndBoldValue("", remainingText),
                )
                views.setTextColor(R.id.widget_header_line, palette.accentInk)
            } else {
                val prefix = "${locCtx.getString(R.string.widget_badge_next_reunion)}: "
                views.setTextViewText(
                    R.id.widget_header_line,
                    buildPrefixAndBoldValue(prefix, remainingText),
                )
                views.setTextColor(R.id.widget_header_line, palette.primaryInk)
            }

            views.setViewVisibility(R.id.widget_emoji, View.VISIBLE)
            views.setTextViewText(R.id.widget_emoji, countdown.emoji)
            val caption = buildString {
                val title = countdown.title?.trim().orEmpty()
                val loc = countdown.location?.trim().orEmpty()
                if (title.isNotEmpty()) append(title)
                if (loc.isNotEmpty()) {
                    if (isNotEmpty()) append(" • ")
                    append(loc)
                }
                if (isCelebratory) {
                    if (isNotEmpty()) append(" • ")
                    append(locCtx.getString(R.string.widget_today_suffix))
                }
            }.ifEmpty { locCtx.getString(R.string.widget_badge_next_reunion) }
            views.setTextViewText(R.id.widget_caption, caption)
            views.setTextColor(
                R.id.widget_caption,
                if (isCelebratory) palette.accentInk else palette.mutedInk,
            )
            return views
        }

        private fun buildStrip1x4(
            context: Context,
            locCtx: Context,
            projection: WidgetProjection,
            countdown: CountdownSlotProjection?,
            phase: CountdownWidgetFormatter.CountdownPhase?,
            discreet: Boolean,
            isCelebratory: Boolean,
            isLight: Boolean,
            nowMs: Long,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_countdown_cardless_1x4)
            val palette = CardlessPalette.of(isLight = isLight, isCelebratory = isCelebratory)
            val (selfLabel, partnerLabel) = CountdownWidgetFormatter.resolveCardlessAvatarLabels(
                languageCode = projection.languageCode,
                partnerInitial = projection.partnerInitial,
                discreet = discreet || !projection.paired,
            )

            applyBridgeStyling(
                views = views,
                selfLabel = selfLabel,
                partnerLabel = partnerLabel,
                palette = palette,
                isLight = isLight,
                isCelebratory = isCelebratory,
                hasDashLine = true,
                useShortDash = true,
                useDoubleHeart = false,
            )

            if (!projection.paired) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(R.string.widget_unpaired_title),
                )
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
                views.setTextViewText(
                    R.id.widget_caption,
                    locCtx.getString(R.string.widget_unpaired_subtitle),
                )
                views.setTextColor(R.id.widget_caption, palette.mutedInk)
                return views
            }

            if (countdown == null || phase == null) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(R.string.widget_empty_cta),
                )
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
                views.setTextViewText(
                    R.id.widget_caption,
                    locCtx.getString(R.string.widget_empty_subtitle_compact),
                )
                views.setTextColor(R.id.widget_caption, palette.mutedInk)
                return views
            }

            val remainingText = formatPhaseRemaining(
                countdown = countdown,
                phase = phase,
                languageCode = projection.languageCode,
                locCtx = locCtx,
                nowMs = nowMs,
                compact = false,
            )
            views.setTextViewText(R.id.widget_remaining, remainingText)
            views.setTextColor(
                R.id.widget_remaining,
                if (isCelebratory) palette.accentInk else palette.primaryInk,
            )

            val caption = if (discreet) {
                locCtx.getString(R.string.widget_discreet_title)
            } else {
                countdown.title?.trim().orEmpty()
                    .ifEmpty { locCtx.getString(R.string.widget_badge_next_reunion) }
            }
            views.setTextViewText(R.id.widget_caption, caption)
            views.setTextColor(
                R.id.widget_caption,
                if (isCelebratory) palette.accentInk else palette.mutedInk,
            )
            return views
        }

        private fun buildSquare2x2(
            context: Context,
            locCtx: Context,
            projection: WidgetProjection,
            countdown: CountdownSlotProjection?,
            phase: CountdownWidgetFormatter.CountdownPhase?,
            discreet: Boolean,
            isCelebratory: Boolean,
            isLight: Boolean,
            nowMs: Long,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_countdown_cardless_2x2)
            val palette = CardlessPalette.of(isLight = isLight, isCelebratory = isCelebratory)
            val (selfLabel, partnerLabel) = CountdownWidgetFormatter.resolveCardlessAvatarLabels(
                languageCode = projection.languageCode,
                partnerInitial = projection.partnerInitial,
                discreet = discreet || !projection.paired,
            )

            applyBridgeStyling(
                views = views,
                selfLabel = selfLabel,
                partnerLabel = partnerLabel,
                palette = palette,
                isLight = isLight,
                isCelebratory = isCelebratory,
                hasDashLine = false,
                useShortDash = false,
                useDoubleHeart = false,
            )

            if (!projection.paired) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(R.string.widget_unpaired_title),
                )
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
                views.setTextViewText(
                    R.id.widget_title,
                    locCtx.getString(R.string.widget_unpaired_subtitle),
                )
                views.setTextColor(R.id.widget_title, palette.mutedInk)
                views.setViewVisibility(R.id.widget_subtitle, View.GONE)
                return views
            }

            if (countdown == null || phase == null) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(R.string.widget_empty_cta),
                )
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
                views.setTextViewText(
                    R.id.widget_title,
                    locCtx.getString(R.string.widget_empty_title_compact),
                )
                views.setTextColor(R.id.widget_title, palette.primaryInk)
                views.setViewVisibility(R.id.widget_subtitle, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_subtitle,
                    locCtx.getString(R.string.widget_empty_subtitle_compact),
                )
                views.setTextColor(R.id.widget_subtitle, palette.mutedInk)
                return views
            }

            if (phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY) {
                val badge = locCtx.getString(R.string.widget_badge_its_time)
                val styled = SpannableStringBuilder(badge).apply {
                    setSpan(RelativeSizeSpan(0.74f), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                views.setTextViewText(R.id.widget_remaining, styled)
                views.setTextColor(
                    R.id.widget_remaining,
                    if (isCelebratory) palette.accentInk else palette.primaryInk,
                )
            } else {
                val styled = buildStyledSquareCountdown(
                    remainingMs = countdown.targetAtEpochMs - nowMs,
                    languageCode = projection.languageCode,
                    palette = palette,
                )
                views.setTextViewText(R.id.widget_remaining, styled)
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
            }

            if (discreet) {
                views.setTextViewText(
                    R.id.widget_title,
                    locCtx.getString(R.string.widget_discreet_title),
                )
                views.setTextColor(R.id.widget_title, palette.primaryInk)
                views.setViewVisibility(R.id.widget_subtitle, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_subtitle,
                    locCtx.getString(R.string.widget_discreet_subtitle),
                )
                views.setTextColor(R.id.widget_subtitle, palette.mutedInk)
                return views
            }

            views.setTextViewText(
                R.id.widget_title,
                countdown.title?.trim().orEmpty()
                    .ifEmpty { locCtx.getString(R.string.widget_badge_next_reunion) },
            )
            views.setTextColor(R.id.widget_title, palette.primaryInk)

            val subtitle = countdown.location?.trim().orEmpty().ifEmpty {
                if (isCelebratory) locCtx.getString(R.string.widget_today_suffix) else ""
            }
            if (subtitle.isNotEmpty()) {
                views.setViewVisibility(R.id.widget_subtitle, View.VISIBLE)
                views.setTextViewText(R.id.widget_subtitle, subtitle)
                views.setTextColor(
                    R.id.widget_subtitle,
                    if (isCelebratory) palette.accentInk else palette.mutedInk,
                )
            } else {
                views.setViewVisibility(R.id.widget_subtitle, View.GONE)
            }
            return views
        }

        private fun buildCompact1x2(
            context: Context,
            locCtx: Context,
            projection: WidgetProjection,
            countdown: CountdownSlotProjection?,
            phase: CountdownWidgetFormatter.CountdownPhase?,
            discreet: Boolean,
            isCelebratory: Boolean,
            isLight: Boolean,
            nowMs: Long,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_countdown_cardless_1x2)
            val palette = CardlessPalette.of(isLight = isLight, isCelebratory = isCelebratory)
            val badgeBg = when {
                isCelebratory -> if (isLight) {
                    R.drawable.bg_widget_cardless_avatar_celebratory_light
                } else {
                    R.drawable.bg_widget_cardless_avatar_celebratory_dark
                }
                isLight -> R.drawable.bg_widget_cardless_avatar_partner_light
                else -> R.drawable.bg_widget_cardless_avatar_partner_dark
            }
            views.setInt(R.id.widget_heart_badge, "setBackgroundResource", badgeBg)
            views.setImageViewResource(
                R.id.widget_bridge_heart,
                if (isCelebratory) R.drawable.ic_widget_celebration else R.drawable.ic_widget_heart_core,
            )

            if (!projection.paired) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(R.string.widget_unpaired_title),
                )
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
                views.setTextViewText(
                    R.id.widget_subtitle,
                    locCtx.getString(R.string.widget_unpaired_subtitle),
                )
                views.setTextColor(R.id.widget_subtitle, palette.mutedInk)
                return views
            }

            if (countdown == null || phase == null) {
                views.setTextViewText(
                    R.id.widget_remaining,
                    locCtx.getString(R.string.widget_empty_cta),
                )
                views.setTextColor(R.id.widget_remaining, palette.primaryInk)
                views.setTextViewText(
                    R.id.widget_subtitle,
                    locCtx.getString(R.string.widget_empty_title_compact),
                )
                views.setTextColor(R.id.widget_subtitle, palette.mutedInk)
                return views
            }

            val remainingText = if (phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY) {
                CountdownWidgetFormatter.formatRemaining(0L, projection.languageCode, compact = true)
            } else {
                CountdownWidgetFormatter.formatRemaining(
                    remainingMs = countdown.targetAtEpochMs - nowMs,
                    languageCode = projection.languageCode,
                    compact = true,
                )
            }
            views.setTextViewText(R.id.widget_remaining, remainingText)
            views.setTextColor(
                R.id.widget_remaining,
                if (isCelebratory) palette.accentInk else palette.primaryInk,
            )

            val subtitle = if (discreet) {
                locCtx.getString(R.string.widget_unpaired_title)
            } else {
                val (selfLabel, partnerLabel) = CountdownWidgetFormatter.resolveCardlessAvatarLabels(
                    languageCode = projection.languageCode,
                    partnerInitial = projection.partnerInitial,
                    discreet = false,
                )
                "$selfLabel ↔ $partnerLabel"
            }
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            views.setTextColor(R.id.widget_subtitle, palette.mutedInk)
            return views
        }

        private fun applyBridgeStyling(
            views: RemoteViews,
            selfLabel: String,
            partnerLabel: String,
            palette: CardlessPalette,
            isLight: Boolean,
            isCelebratory: Boolean,
            hasDashLine: Boolean,
            useShortDash: Boolean,
            useDoubleHeart: Boolean,
        ) {
            val selfBg = when {
                isCelebratory -> if (isLight) {
                    R.drawable.bg_widget_cardless_avatar_celebratory_light
                } else {
                    R.drawable.bg_widget_cardless_avatar_celebratory_dark
                }
                isLight -> R.drawable.bg_widget_cardless_avatar_self_light
                else -> R.drawable.bg_widget_cardless_avatar_self_dark
            }
            val partnerBg = when {
                isCelebratory -> if (isLight) {
                    R.drawable.bg_widget_cardless_avatar_celebratory_light
                } else {
                    R.drawable.bg_widget_cardless_avatar_celebratory_dark
                }
                isLight -> R.drawable.bg_widget_cardless_avatar_partner_light
                else -> R.drawable.bg_widget_cardless_avatar_partner_dark
            }
            views.setInt(R.id.widget_avatar_self_bg, "setBackgroundResource", selfBg)
            views.setInt(R.id.widget_avatar_partner_bg, "setBackgroundResource", partnerBg)
            views.setTextViewText(R.id.widget_avatar_self, selfLabel)
            views.setTextColor(R.id.widget_avatar_self, palette.primaryInk)
            views.setTextViewText(R.id.widget_avatar_partner, partnerLabel)
            views.setTextColor(
                R.id.widget_avatar_partner,
                if (isCelebratory) palette.accentInk else palette.partnerInk,
            )

            if (hasDashLine) {
                val dashRes = if (useShortDash) {
                    if (isLight) {
                        R.drawable.bg_widget_cardless_dash_short_light
                    } else {
                        R.drawable.bg_widget_cardless_dash_short_dark
                    }
                } else {
                    if (isLight) {
                        R.drawable.bg_widget_cardless_dash_line_light
                    } else {
                        R.drawable.bg_widget_cardless_dash_line_dark
                    }
                }
                views.setImageViewResource(R.id.widget_bridge_line, dashRes)
            }

            val heartRes = when {
                useDoubleHeart && isCelebratory -> R.drawable.ic_widget_double_heart_celebratory
                useDoubleHeart -> R.drawable.ic_widget_double_heart
                isCelebratory -> R.drawable.ic_widget_celebration
                else -> R.drawable.ic_widget_heart_core
            }
            views.setImageViewResource(R.id.widget_bridge_heart, heartRes)
        }

        private fun formatPhaseRemaining(
            countdown: CountdownSlotProjection,
            phase: CountdownWidgetFormatter.CountdownPhase,
            languageCode: String,
            locCtx: Context,
            nowMs: Long,
            compact: Boolean,
        ): String {
            return if (phase == CountdownWidgetFormatter.CountdownPhase.CELEBRATORY) {
                locCtx.getString(R.string.widget_badge_its_time)
            } else {
                CountdownWidgetFormatter.formatRemaining(
                    remainingMs = countdown.targetAtEpochMs - nowMs,
                    languageCode = languageCode,
                    compact = compact,
                )
            }
        }

        private fun buildPrefixAndBoldValue(prefix: String, value: String): CharSequence {
            val sb = SpannableStringBuilder()
            sb.append(prefix)
            val start = sb.length
            sb.append(value)
            sb.setSpan(StyleSpan(Typeface.BOLD), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            return sb
        }

        private fun buildStyledSquareCountdown(
            remainingMs: Long,
            languageCode: String,
            palette: CardlessPalette,
        ): CharSequence {
            val segments = CountdownWidgetFormatter.formatRemainingSegments(remainingMs, languageCode)
            if (segments.isEmpty()) {
                return CountdownWidgetFormatter.formatRemaining(remainingMs, languageCode, compact = true)
            }
            val sb = SpannableStringBuilder()
            segments.forEachIndexed { index, (num, unit) ->
                if (index > 0) {
                    sb.append(" ")
                }
                val isTrailingMinutes = segments.size > 1 && unit == "m"
                val numStart = sb.length
                sb.append(num)
                if (isTrailingMinutes) {
                    sb.setSpan(RelativeSizeSpan(0.65f), numStart, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    sb.setSpan(
                        ForegroundColorSpan(palette.accentInk),
                        numStart,
                        sb.length,
                        Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
                val unitStart = sb.length
                sb.append(unit)
                sb.setSpan(
                    RelativeSizeSpan(if (isTrailingMinutes) 0.65f else 0.56f),
                    unitStart,
                    sb.length,
                    Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                sb.setSpan(
                    ForegroundColorSpan(if (isTrailingMinutes) palette.accentInk else palette.partnerInk),
                    unitStart,
                    sb.length,
                    Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
            }
            return sb
        }

        private fun buildLaunchHomePendingIntent(context: Context, appWidgetId: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = CountdownWidgetProvider.ACTION_WIDGET_TAP
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(DeepSkyFirebaseMessagingService.EXTRA_NOTIFICATION_ROUTE, "home")
            }
            return PendingIntent.getActivity(
                context,
                72000 + (appWidgetId and 0x3FFF),
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }

    private data class CardlessPalette(
        val primaryInk: Int,
        val mutedInk: Int,
        val partnerInk: Int,
        val accentInk: Int,
    ) {
        companion object {
            fun of(isLight: Boolean, isCelebratory: Boolean): CardlessPalette {
                return if (isLight) {
                    CardlessPalette(
                        primaryInk = Color.parseColor("#3D0026"),
                        mutedInk = Color.parseColor("#624758"),
                        partnerInk = Color.parseColor(if (isCelebratory) "#855A00" else "#A43073"),
                        accentInk = Color.parseColor("#855A00"),
                    )
                } else {
                    CardlessPalette(
                        primaryInk = Color.parseColor("#FFF1F2"),
                        mutedInk = Color.parseColor("#DAC0C9"),
                        partnerInk = Color.parseColor(if (isCelebratory) "#FDE68A" else "#FDA4AF"),
                        accentInk = Color.parseColor("#FDE68A"),
                    )
                }
            }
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
