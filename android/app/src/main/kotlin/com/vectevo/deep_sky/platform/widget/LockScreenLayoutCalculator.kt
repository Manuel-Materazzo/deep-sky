package com.vectevo.deep_sky.platform.widget

import kotlin.math.min

/**
 * Pure-Kotlin layout calculator for the opt-in `FLAG_LOCK` lock-screen wallpaper
 * composer (`S5b-AND-01`, `S5b-QA-01`, `ADR-0015`).
 *
 * Every coordinate is computed strictly proportionally to `(canvasWidth, canvasHeight)`
 * so Flutter's WYSIWYG preview (`LockScreenLayoutCalculator` in Dart) and Android's
 * native wallpaper bitmap match 1:1 with zero dead zones.
 */
object LockScreenLayoutCalculator {

    const val MIN_OFFSET_PERCENT: Int = 0
    const val MAX_OFFSET_PERCENT: Int = 100
    const val DEFAULT_HORIZONTAL_PERCENT: Int = 50
    const val DEFAULT_VERTICAL_PERCENT: Int = 58
    const val DEFAULT_OFFSET_PERCENT: Int = DEFAULT_VERTICAL_PERCENT

    const val MIN_SCALE_PERCENT: Int = 50
    const val MAX_SCALE_PERCENT: Int = 115
    const val DEFAULT_SCALE_PERCENT: Int = 100

    const val SAFE_LEFT_FRACTION: Float = 0.045f
    const val SAFE_RIGHT_FRACTION: Float = 0.955f
    const val SAFE_TOP_FRACTION: Float = 0.10f
    const val SAFE_BOTTOM_FRACTION: Float = 0.90f

    enum class CardShape(val storageValue: String) {
        CARD("card"),
        CARDLESS("cardless"),
        PILL("pill"),
        SQUARE("square"),
        CIRCLE("circle"),
        ;

        companion object {
            fun fromStorage(raw: String?): CardShape {
                return when (raw?.trim()?.lowercase()) {
                    "cardless" -> CARDLESS
                    "pill" -> PILL
                    "square" -> SQUARE
                    "circle" -> CIRCLE
                    else -> CARD
                }
            }
        }
    }

    data class CardBounds(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
        val cornerRadius: Float,
        val shape: CardShape = CardShape.CARD,
        val safeLeft: Float = 0f,
        val safeTop: Float = 0f,
        val safeRight: Float = 0f,
        val safeBottom: Float = 0f,
    ) {
        val width: Float get() = right - left
        val height: Float get() = bottom - top
    }

    fun clampOffsetPercent(rawPercent: Int): Int =
        rawPercent.coerceIn(MIN_OFFSET_PERCENT, MAX_OFFSET_PERCENT)

    fun clampScalePercent(rawPercent: Int): Int =
        rawPercent.coerceIn(MIN_SCALE_PERCENT, MAX_SCALE_PERCENT)

    fun computeCardBounds(
        canvasWidth: Int,
        canvasHeight: Int,
        offsetPercent: Int,
        discreet: Boolean,
        horizontalOffsetPercent: Int = DEFAULT_HORIZONTAL_PERCENT,
        shape: CardShape = CardShape.CARD,
        scalePercent: Int = DEFAULT_SCALE_PERCENT,
    ): CardBounds {
        val w = canvasWidth.coerceAtLeast(1).toFloat()
        val h = canvasHeight.coerceAtLeast(1).toFloat()
        val scale = clampScalePercent(scalePercent) / 100f
        val xFrac = clampOffsetPercent(horizontalOffsetPercent) / 100f
        val yFrac = clampOffsetPercent(offsetPercent) / 100f

        val safeLeft = w * SAFE_LEFT_FRACTION
        val safeRight = w * SAFE_RIGHT_FRACTION
        val safeTop = h * SAFE_TOP_FRACTION
        val safeBottom = h * SAFE_BOTTOM_FRACTION
        val maxW = (safeRight - safeLeft).coerceAtLeast(1f)
        val maxH = (safeBottom - safeTop).coerceAtLeast(1f)

        val cardWidth: Float
        val cardHeight: Float
        val cornerRadius: Float

        when (shape) {
            CardShape.CARD -> {
                cardWidth = (w * 0.86f * scale).coerceIn(w * 0.38f, maxW)
                val rawH = if (discreet) cardWidth * 0.27f else cardWidth * 0.50f
                cardHeight = rawH.coerceIn(w * 0.10f, min(maxH, h * 0.38f))
                cornerRadius = cardWidth * 0.068f
            }
            CardShape.CARDLESS -> {
                cardWidth = (w * 0.86f * scale).coerceIn(w * 0.38f, maxW)
                val rawH = if (discreet) cardWidth * 0.26f else cardWidth * 0.34f
                cardHeight = rawH.coerceIn(w * 0.10f, min(maxH, h * 0.28f))
                cornerRadius = cardWidth * 0.05f
            }
            CardShape.PILL -> {
                cardWidth = (w * 0.76f * scale).coerceIn(w * 0.34f, maxW)
                cardHeight = (w * 0.165f * scale).coerceIn(w * 0.075f, min(maxH, w * 0.22f))
                cornerRadius = cardHeight / 2f
            }
            CardShape.SQUARE -> {
                val maxSide = min(maxW * 0.68f, maxH * 0.46f)
                val side = (w * 0.44f * scale).coerceIn(w * 0.18f, maxSide.coerceAtLeast(w * 0.18f))
                cardWidth = side
                cardHeight = side
                cornerRadius = side * 0.18f
            }
            CardShape.CIRCLE -> {
                val maxDiameter = min(maxW * 0.56f, maxH * 0.38f)
                val diameter = (w * 0.36f * scale).coerceIn(w * 0.16f, maxDiameter.coerceAtLeast(w * 0.16f))
                cardWidth = diameter
                cardHeight = diameter
                cornerRadius = diameter / 2f
            }
        }

        val usableW = (maxW - cardWidth).coerceAtLeast(0f)
        val usableH = (maxH - cardHeight).coerceAtLeast(0f)
        val left = safeLeft + usableW * xFrac
        val top = safeTop + usableH * yFrac

        return CardBounds(
            left = left,
            top = top,
            right = left + cardWidth,
            bottom = top + cardHeight,
            cornerRadius = cornerRadius,
            shape = shape,
            safeLeft = safeLeft,
            safeTop = safeTop,
            safeRight = safeRight,
            safeBottom = safeBottom,
        )
    }

    /**
     * Computes square-ish Drawing widget bounds for the multi-widget `FLAG_LOCK`
     * composer (`ADR-0016`), supporting `CARD` and transparent `CARDLESS` shapes.
     */
    fun computeDrawingBounds(
        canvasWidth: Int,
        canvasHeight: Int,
        offsetPercent: Int,
        discreet: Boolean,
        horizontalOffsetPercent: Int = DEFAULT_HORIZONTAL_PERCENT,
        shape: CardShape = CardShape.CARD,
        scalePercent: Int = DEFAULT_SCALE_PERCENT,
    ): CardBounds {
        val w = canvasWidth.coerceAtLeast(1).toFloat()
        val h = canvasHeight.coerceAtLeast(1).toFloat()
        val scale = clampScalePercent(scalePercent) / 100f
        val xFrac = clampOffsetPercent(horizontalOffsetPercent) / 100f
        val yFrac = clampOffsetPercent(offsetPercent) / 100f

        val safeLeft = w * SAFE_LEFT_FRACTION
        val safeRight = w * SAFE_RIGHT_FRACTION
        val safeTop = h * SAFE_TOP_FRACTION
        val safeBottom = h * SAFE_BOTTOM_FRACTION
        val maxW = (safeRight - safeLeft).coerceAtLeast(1f)
        val maxH = (safeBottom - safeTop).coerceAtLeast(1f)

        val resolvedShape = if (shape == CardShape.CARDLESS) CardShape.CARDLESS else CardShape.CARD
        val cardWidth = (w * 0.78f * scale).coerceIn(w * 0.34f, maxW)
        val rawHeight = if (discreet) cardWidth * 0.30f else cardWidth * 0.76f
        val cardHeight = rawHeight.coerceIn(w * 0.10f, min(maxH * 0.58f, h * 0.42f))
        val cornerRadius = if (resolvedShape == CardShape.CARDLESS) 0f else cardWidth * 0.068f

        val usableW = (maxW - cardWidth).coerceAtLeast(0f)
        val usableH = (maxH - cardHeight).coerceAtLeast(0f)
        val left = safeLeft + usableW * xFrac
        val top = safeTop + usableH * yFrac

        return CardBounds(
            left = left,
            top = top,
            right = left + cardWidth,
            bottom = top + cardHeight,
            cornerRadius = cornerRadius,
            shape = resolvedShape,
            safeLeft = safeLeft,
            safeTop = safeTop,
            safeRight = safeRight,
            safeBottom = safeBottom,
        )
    }
}
