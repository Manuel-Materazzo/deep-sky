package com.vectevo.deep_sky.platform.widget

import kotlin.math.roundToInt

/**
 * Pure-Kotlin layout calculator for the opt-in `FLAG_LOCK` lock-screen wallpaper
 * composer (`S5b-AND-01`, `S5b-QA-01`, `ADR-0015`).
 */
object LockScreenLayoutCalculator {

    const val MIN_OFFSET_PERCENT: Int = 20
    const val MAX_OFFSET_PERCENT: Int = 82
    const val DEFAULT_OFFSET_PERCENT: Int = 58

    data class CardBounds(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
        val cornerRadius: Float,
    ) {
        val width: Float get() = right - left
        val height: Float get() = bottom - top
    }

    fun clampOffsetPercent(rawPercent: Int): Int =
        rawPercent.coerceIn(MIN_OFFSET_PERCENT, MAX_OFFSET_PERCENT)

    fun computeCardBounds(
        canvasWidth: Int,
        canvasHeight: Int,
        offsetPercent: Int,
        discreet: Boolean,
    ): CardBounds {
        val w = canvasWidth.coerceAtLeast(320).toFloat()
        val h = canvasHeight.coerceAtLeast(480).toFloat()
        val clampedPct = clampOffsetPercent(offsetPercent) / 100f

        val horizontalPadding = w * 0.065f
        val cardWidth = (w - horizontalPadding * 2f).coerceAtLeast(160f)
        val cardHeight = if (discreet) {
            (h * 0.115f).coerceIn(112f, 260f)
        } else {
            (cardWidth * 0.50f).coerceIn(180f, h * 0.34f)
        }

        val minTop = h * 0.16f
        val maxTop = (h * 0.86f - cardHeight).coerceAtLeast(minTop)
        val rawCenterY = h * clampedPct
        val top = (rawCenterY - cardHeight / 2f).coerceIn(minTop, maxTop)
        val cornerRadius = (cardWidth * 0.068f).roundToInt().toFloat().coerceIn(18f, 54f)

        return CardBounds(
            left = horizontalPadding,
            top = top,
            right = horizontalPadding + cardWidth,
            bottom = top + cardHeight,
            cornerRadius = cornerRadius,
        )
    }
}
