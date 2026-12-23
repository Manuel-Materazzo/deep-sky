package com.vectevo.deep_sky.platform.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.vectevo.deep_sky.MainActivity
import com.vectevo.deep_sky.R
import com.vectevo.deep_sky.platform.push.DeepSkyFirebaseMessagingService

/**
 * Android Drawing AppWidgetProvider (card variant, `home_screen|keyguard`,
 * `S6-AND-01`, `F-05`, `F-13`, `S-02`, `V-06`, `N-07`, `ADR-0016`).
 */
class DrawingWidgetProvider : AppWidgetProvider() {

    companion object {
        const val ACTION_DRAWING_WIDGET_TAP = "com.vectevo.deep_sky.action.DRAWING_WIDGET_TAP"

        fun updateAllWidgets(context: Context) {
            val appCtx = context.applicationContext
            val manager = AppWidgetManager.getInstance(appCtx) ?: return
            val ids = manager.getAppWidgetIds(
                ComponentName(appCtx, DrawingWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            val coordinator = HomeWidgetCoordinator(appCtx)
            val projection = coordinator.loadProjection()
            val previewFile = coordinator.loadDrawingPreviewFile()
            for (appWidgetId in ids) {
                val options = manager.getAppWidgetOptions(appWidgetId)
                val views = buildRemoteViews(
                    context = appCtx,
                    appWidgetId = appWidgetId,
                    options = options,
                    projection = projection,
                    previewFilePath = previewFile?.absolutePath,
                )
                manager.updateAppWidget(appWidgetId, views)
            }
        }

        private fun buildRemoteViews(
            context: Context,
            appWidgetId: Int,
            options: Bundle?,
            projection: WidgetProjection,
            previewFilePath: String?,
        ): RemoteViews {
            val hostCategory = options?.getInt(
                AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,
                AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN,
            ) ?: AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
            val isKeyguard = (hostCategory and AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD) != 0
            val locCtx = HomeWidgetCoordinator(context).localizedContext(projection.languageCode)
            val isLight = projection.themeMode == "light"
            val views = RemoteViews(context.packageName, R.layout.widget_drawing_card)

            views.setInt(
                R.id.widget_root,
                "setBackgroundResource",
                if (isLight) R.drawable.bg_widget_card_light else R.drawable.bg_widget_card_dark,
            )
            val primaryInk = Color.parseColor(if (isLight) "#3D0026" else "#FFF1F2")
            val mutedInk = Color.parseColor(if (isLight) "#624758" else "#DAC0C9")

            val drawing = projection.drawing
            val hasActive = projection.paired && drawing != null
            val discreet = if (hasActive) {
                CountdownWidgetFormatter.resolveDiscreet(
                    isKeyguard = isKeyguard,
                    discreetHomeWidgets = projection.discreetHomeWidgets,
                    showFullDetailsOnLockScreen = projection.showFullDetailsOnLockScreen,
                )
            } else {
                true
            }

            if (!projection.paired) {
                views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                views.setViewVisibility(R.id.widget_empty_center, View.VISIBLE)
                views.setViewVisibility(R.id.widget_drawing_initial, View.GONE)
                views.setViewVisibility(R.id.widget_drawing_note, View.GONE)
                views.setTextViewText(R.id.widget_drawing_badge, locCtx.getString(R.string.widget_unpaired_title))
                views.setTextViewText(R.id.widget_empty_title, locCtx.getString(R.string.widget_unpaired_title))
                views.setTextViewText(R.id.widget_empty_subtitle, locCtx.getString(R.string.widget_unpaired_subtitle))
                views.setTextViewText(R.id.widget_drawing_title, locCtx.getString(R.string.widget_drawing_label))
                views.setTextViewText(R.id.widget_drawing_cta, locCtx.getString(R.string.widget_drawing_cta_start))
            } else if (drawing == null) {
                views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                views.setViewVisibility(R.id.widget_empty_center, View.VISIBLE)
                views.setViewVisibility(R.id.widget_drawing_initial, View.GONE)
                views.setViewVisibility(R.id.widget_drawing_note, View.GONE)
                views.setTextViewText(R.id.widget_drawing_badge, locCtx.getString(R.string.widget_drawing_empty_badge))
                views.setTextViewText(R.id.widget_empty_title, locCtx.getString(R.string.widget_drawing_empty_title))
                views.setTextViewText(R.id.widget_empty_subtitle, locCtx.getString(R.string.widget_drawing_empty_subtitle))
                views.setTextViewText(R.id.widget_drawing_title, locCtx.getString(R.string.widget_drawing_label))
                views.setTextViewText(R.id.widget_drawing_cta, locCtx.getString(R.string.widget_drawing_cta_start))
            } else if (discreet) {
                // Strict S-02 discreet posture: hide drawing bitmap, partner initial, title, and note.
                views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                views.setViewVisibility(R.id.widget_empty_center, View.VISIBLE)
                views.setViewVisibility(R.id.widget_drawing_initial, View.GONE)
                views.setViewVisibility(R.id.widget_drawing_note, View.GONE)
                val genericLabel = if (drawing.isMyTurn) {
                    locCtx.getString(R.string.widget_drawing_discreet_turn)
                } else {
                    locCtx.getString(R.string.widget_drawing_discreet_idle)
                }
                views.setTextViewText(R.id.widget_drawing_badge, genericLabel)
                views.setTextViewText(R.id.widget_empty_title, genericLabel)
                views.setTextViewText(R.id.widget_empty_subtitle, locCtx.getString(R.string.widget_discreet_subtitle))
                views.setTextViewText(R.id.widget_drawing_title, locCtx.getString(R.string.widget_drawing_label))
                views.setTextViewText(R.id.widget_drawing_cta, locCtx.getString(R.string.widget_drawing_cta_draw))
            } else {
                val bitmap = if (drawing.hasPreviewImage && !previewFilePath.isNullOrEmpty()) {
                    runCatching { BitmapFactory.decodeFile(previewFilePath) }.getOrNull()
                } else {
                    null
                }
                if (bitmap != null) {
                    views.setImageViewBitmap(R.id.widget_drawing_image, bitmap)
                    views.setViewVisibility(R.id.widget_drawing_image, View.VISIBLE)
                    views.setViewVisibility(R.id.widget_empty_center, View.GONE)
                } else {
                    views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                    views.setViewVisibility(R.id.widget_empty_center, View.VISIBLE)
                    views.setTextViewText(R.id.widget_empty_title, drawing.title ?: locCtx.getString(R.string.widget_drawing_label))
                    views.setTextViewText(R.id.widget_empty_subtitle, locCtx.getString(R.string.widget_drawing_empty_subtitle))
                }
                views.setTextViewText(
                    R.id.widget_drawing_badge,
                    if (drawing.isMyTurn) {
                        locCtx.getString(R.string.widget_drawing_your_turn)
                    } else {
                        locCtx.getString(R.string.widget_drawing_waiting)
                    },
                )
                views.setTextViewText(
                    R.id.widget_drawing_title,
                    drawing.title ?: locCtx.getString(R.string.widget_drawing_label),
                )
                val initial = drawing.authorInitial?.takeIf { it.isNotEmpty() }
                if (initial != null) {
                    views.setTextViewText(R.id.widget_drawing_initial, initial)
                    views.setViewVisibility(R.id.widget_drawing_initial, View.VISIBLE)
                } else {
                    views.setViewVisibility(R.id.widget_drawing_initial, View.GONE)
                }
                val note = drawing.latestNote?.takeIf { it.isNotEmpty() }
                if (note != null) {
                    views.setTextViewText(R.id.widget_drawing_note, note)
                    views.setViewVisibility(R.id.widget_drawing_note, View.VISIBLE)
                } else {
                    views.setViewVisibility(R.id.widget_drawing_note, View.GONE)
                }
                views.setTextViewText(R.id.widget_drawing_cta, locCtx.getString(R.string.widget_drawing_cta_draw))
            }

            views.setTextColor(R.id.widget_empty_title, primaryInk)
            views.setTextColor(R.id.widget_empty_subtitle, mutedInk)
            views.setTextColor(R.id.widget_drawing_title, primaryInk)
            views.setTextColor(R.id.widget_drawing_note, mutedInk)

            views.setOnClickPendingIntent(
                R.id.widget_root,
                buildLaunchDrawingPendingIntent(context, appWidgetId),
            )
            return views
        }

        fun buildLaunchDrawingPendingIntent(context: Context, appWidgetId: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_DRAWING_WIDGET_TAP
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(DeepSkyFirebaseMessagingService.EXTRA_NOTIFICATION_ROUTE, "drawing")
            }
            return PendingIntent.getActivity(
                context,
                74000 + (appWidgetId and 0x3FFF),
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
}
