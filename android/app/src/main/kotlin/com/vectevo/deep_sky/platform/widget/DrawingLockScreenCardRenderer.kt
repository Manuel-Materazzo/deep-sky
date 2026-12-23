package com.vectevo.deep_sky.platform.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import com.vectevo.deep_sky.R
import kotlin.math.min

/**
 * Renders the Drawing widget (card or transparent floating cardless) onto the
 * `FLAG_LOCK` lock-screen wallpaper surface (`S6-AND-01`, `S-02`, `ADR-0016`).
 */
class DrawingLockScreenCardRenderer {

    fun render(
        canvas: Canvas,
        bounds: LockScreenLayoutCalculator.CardBounds,
        projection: WidgetProjection,
        drawingBitmap: Bitmap?,
        localizedCtx: Context,
    ) {
        val drawing = projection.drawing ?: return
        val discreet = !projection.showFullDetailsOnLockScreen
        val isCardless = bounds.shape == LockScreenLayoutCalculator.CardShape.CARDLESS
        val rect = RectF(bounds.left, bounds.top, bounds.right, bounds.bottom)
        val radius = bounds.cornerRadius

        if (!isCardless) {
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#E613091E")
            }
            canvas.drawRoundRect(rect, radius, radius, bgPaint)

            // Subtle dot-grid background
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#24FFF1F2")
            }
            val step = (bounds.width * 0.055f).coerceAtLeast(12f)
            var y = rect.top + step
            while (y < rect.bottom - step * 0.5f) {
                var x = rect.left + step
                while (x < rect.right - step * 0.5f) {
                    canvas.drawCircle(x, y, 2f, dotPaint)
                    x += step
                }
                y += step
            }

            val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = (bounds.width * 0.005f).coerceAtLeast(2f)
                color = Color.parseColor("#4DFFAFD3")
            }
            canvas.drawRoundRect(rect, radius, radius, borderPaint)
        }

        val pad = bounds.width * 0.05f
        val textPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FFF1F2")
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textSize = (bounds.width * 0.045f).coerceAtLeast(24f)
            if (isCardless) {
                setShadowLayer(8f, 0f, 2f, Color.parseColor("#AA000000"))
            }
        }

        if (discreet) {
            val label = if (drawing.isMyTurn) {
                localizedCtx.getString(R.string.widget_drawing_discreet_turn)
            } else {
                localizedCtx.getString(R.string.widget_drawing_discreet_idle)
            }
            val sub = localizedCtx.getString(R.string.widget_discreet_subtitle)
            val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#DAC0C9")
                textSize = (bounds.width * 0.036f).coerceAtLeast(18f)
            }
            val centerX = rect.centerX()
            val labelW = textPaint.measureText(label)
            val subW = subPaint.measureText(sub)
            canvas.drawText(label, centerX - labelW / 2f, rect.centerY() - 8f, textPaint)
            canvas.drawText(sub, centerX - subW / 2f, rect.centerY() + subPaint.textSize + 6f, subPaint)
            return
        }

        val badgeText = if (drawing.isMyTurn) {
            localizedCtx.getString(R.string.widget_drawing_your_turn)
        } else {
            localizedCtx.getString(R.string.widget_drawing_waiting)
        }
        canvas.drawText(badgeText, rect.left + pad, rect.top + pad + textPaint.textSize * 0.85f, textPaint)

        val footerReserve = if (!drawing.latestNote.isNullOrBlank()) bounds.height * 0.16f else bounds.height * 0.08f
        val artTop = rect.top + pad + textPaint.textSize * 1.4f
        val artBottom = rect.bottom - pad - footerReserve
        if (drawingBitmap != null && artBottom > artTop + 16f) {
            val availW = rect.width() - pad * 2f
            val availH = artBottom - artTop
            val side = min(availW, availH)
            val artLeft = rect.centerX() - side / 2f
            val artTopCentered = artTop + (availH - side) / 2f
            val dst = RectF(artLeft, artTopCentered, artLeft + side, artTopCentered + side)
            canvas.drawBitmap(drawingBitmap, null, dst, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        }

        val note = drawing.latestNote?.trim().orEmpty()
        if (note.isNotEmpty()) {
            val notePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#DAC0C9")
                textSize = (bounds.width * 0.036f).coerceAtLeast(18f)
                if (isCardless) {
                    setShadowLayer(6f, 0f, 1f, Color.parseColor("#AA000000"))
                }
            }
            val ellipsized = TextUtils.ellipsize(note, notePaint, rect.width() - pad * 2f, TextUtils.TruncateAt.END)
            canvas.drawText(ellipsized.toString(), rect.left + pad, rect.bottom - pad, notePaint)
        }
    }
}
