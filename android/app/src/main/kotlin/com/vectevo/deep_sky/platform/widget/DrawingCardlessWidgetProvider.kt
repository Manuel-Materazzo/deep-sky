package com.vectevo.deep_sky.platform.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.graphics.BitmapFactory
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.vectevo.deep_sky.R

/**
 * Transparent floating cardless Drawing AppWidgetProvider (`home_screen|keyguard`,
 * `S6-AND-01`, `F-05`, `F-13`, `S-02`, `ADR-0016`).
 */
class DrawingCardlessWidgetProvider : AppWidgetProvider() {

    companion object {
        fun updateAllWidgets(context: Context) {
            val appCtx = context.applicationContext
            val manager = AppWidgetManager.getInstance(appCtx) ?: return
            val ids = manager.getAppWidgetIds(
                ComponentName(appCtx, DrawingCardlessWidgetProvider::class.java),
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
            val views = RemoteViews(context.packageName, R.layout.widget_drawing_cardless)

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

            if (!projection.paired || drawing == null) {
                views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                views.setViewVisibility(R.id.widget_empty_title, View.VISIBLE)
                views.setViewVisibility(R.id.widget_drawing_initial, View.GONE)
                views.setViewVisibility(R.id.widget_drawing_note, View.GONE)
                views.setTextViewText(
                    R.id.widget_drawing_badge,
                    if (!projection.paired) {
                        locCtx.getString(R.string.widget_unpaired_title)
                    } else {
                        locCtx.getString(R.string.widget_drawing_empty_badge)
                    },
                )
                views.setTextViewText(
                    R.id.widget_empty_title,
                    if (!projection.paired) {
                        locCtx.getString(R.string.widget_unpaired_subtitle)
                    } else {
                        locCtx.getString(R.string.widget_drawing_empty_title)
                    },
                )
            } else if (discreet) {
                // Strict S-02 discreet posture: hide drawing bitmap, partner initial, and note.
                views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                views.setViewVisibility(R.id.widget_empty_title, View.VISIBLE)
                views.setViewVisibility(R.id.widget_drawing_initial, View.GONE)
                views.setViewVisibility(R.id.widget_drawing_note, View.GONE)
                val genericLabel = if (drawing.isMyTurn) {
                    locCtx.getString(R.string.widget_drawing_discreet_turn)
                } else {
                    locCtx.getString(R.string.widget_drawing_discreet_idle)
                }
                views.setTextViewText(R.id.widget_drawing_badge, genericLabel)
                views.setTextViewText(R.id.widget_empty_title, locCtx.getString(R.string.widget_discreet_subtitle))
            } else {
                val bitmap = if (drawing.hasPreviewImage && !previewFilePath.isNullOrEmpty()) {
                    runCatching { BitmapFactory.decodeFile(previewFilePath) }.getOrNull()
                } else {
                    null
                }
                if (bitmap != null) {
                    views.setImageViewBitmap(R.id.widget_drawing_image, bitmap)
                    views.setViewVisibility(R.id.widget_drawing_image, View.VISIBLE)
                    views.setViewVisibility(R.id.widget_empty_title, View.GONE)
                } else {
                    views.setViewVisibility(R.id.widget_drawing_image, View.GONE)
                    views.setViewVisibility(R.id.widget_empty_title, View.VISIBLE)
                    views.setTextViewText(R.id.widget_empty_title, drawing.title ?: locCtx.getString(R.string.widget_drawing_label))
                }
                views.setTextViewText(
                    R.id.widget_drawing_badge,
                    if (drawing.isMyTurn) {
                        locCtx.getString(R.string.widget_drawing_your_turn)
                    } else {
                        locCtx.getString(R.string.widget_drawing_waiting)
                    },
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
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                DrawingWidgetProvider.buildLaunchDrawingPendingIntent(context, 1000 + appWidgetId),
            )
            return views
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
