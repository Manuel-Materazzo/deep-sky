package com.vectevo.deep_sky.platform.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LockScreenLayoutCalculatorTest {

    @Test
    fun `clampOffsetPercent and clampScalePercent enforce exact safe ranges`() {
        assertEquals(
            LockScreenLayoutCalculator.MIN_OFFSET_PERCENT,
            LockScreenLayoutCalculator.clampOffsetPercent(-10),
        )
        assertEquals(
            LockScreenLayoutCalculator.MAX_OFFSET_PERCENT,
            LockScreenLayoutCalculator.clampOffsetPercent(120),
        )
        assertEquals(58, LockScreenLayoutCalculator.clampOffsetPercent(58))

        assertEquals(
            LockScreenLayoutCalculator.MIN_SCALE_PERCENT,
            LockScreenLayoutCalculator.clampScalePercent(40),
        )
        assertEquals(
            LockScreenLayoutCalculator.MAX_SCALE_PERCENT,
            LockScreenLayoutCalculator.clampScalePercent(150),
        )
        assertEquals(100, LockScreenLayoutCalculator.clampScalePercent(100))
    }

    @Test
    fun `computeCardBounds stays within safe bounds across all shapes, scales, and 2D positions`() {
        val sizes = listOf(1080 to 2400, 1440 to 3200, 720 to 1280)
        for ((w, h) in sizes) {
            for (shape in LockScreenLayoutCalculator.CardShape.entries) {
                for (discreet in listOf(true, false)) {
                    for (scale in listOf(50, 75, 100, 115)) {
                        for (xPct in listOf(0, 50, 100)) {
                            for (yPct in listOf(0, 58, 100)) {
                                val bounds = LockScreenLayoutCalculator.computeCardBounds(
                                    canvasWidth = w,
                                    canvasHeight = h,
                                    offsetPercent = yPct,
                                    discreet = discreet,
                                    horizontalOffsetPercent = xPct,
                                    shape = shape,
                                    scalePercent = scale,
                                )
                                assertTrue(bounds.left >= bounds.safeLeft - 0.01f)
                                assertTrue(bounds.right <= bounds.safeRight + 0.01f)
                                assertTrue(bounds.top >= bounds.safeTop - 0.01f)
                                assertTrue(bounds.bottom <= bounds.safeBottom + 0.01f)
                                assertTrue(bounds.width > 0f && bounds.height > 0f)
                                if (shape == LockScreenLayoutCalculator.CardShape.SQUARE ||
                                    shape == LockScreenLayoutCalculator.CardShape.CIRCLE
                                ) {
                                    assertEquals(bounds.width, bounds.height, 0.05f)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Test
    fun `computeCardBounds is strictly proportional across scaled canvas dimensions`() {
        for (shape in LockScreenLayoutCalculator.CardShape.entries) {
            val full = LockScreenLayoutCalculator.computeCardBounds(
                canvasWidth = 1080,
                canvasHeight = 2400,
                offsetPercent = 64,
                discreet = false,
                horizontalOffsetPercent = 25,
                shape = shape,
                scalePercent = 92,
            )
            val quarter = LockScreenLayoutCalculator.computeCardBounds(
                canvasWidth = 270,
                canvasHeight = 600,
                offsetPercent = 64,
                discreet = false,
                horizontalOffsetPercent = 25,
                shape = shape,
                scalePercent = 92,
            )
            assertEquals(full.left / 1080f, quarter.left / 270f, 1e-4f)
            assertEquals(full.top / 2400f, quarter.top / 600f, 1e-4f)
            assertEquals(full.width / 1080f, quarter.width / 270f, 1e-4f)
            assertEquals(full.height / 2400f, quarter.height / 600f, 1e-4f)
            assertEquals(full.cornerRadius / 1080f, quarter.cornerRadius / 270f, 1e-4f)
        }
    }

    @Test
    fun `horizontal positioning moves non-full-width shapes cleanly from left to right`() {
        val leftSquare = LockScreenLayoutCalculator.computeCardBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 58,
            discreet = false,
            horizontalOffsetPercent = 0,
            shape = LockScreenLayoutCalculator.CardShape.SQUARE,
        )
        val rightSquare = LockScreenLayoutCalculator.computeCardBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 58,
            discreet = false,
            horizontalOffsetPercent = 100,
            shape = LockScreenLayoutCalculator.CardShape.SQUARE,
        )
        assertTrue(rightSquare.left > leftSquare.left + 300f)
        assertEquals(leftSquare.top, rightSquare.top, 0.01f)
    }

    @Test
    fun `computeRenderFingerprint tracks shape, 2D position, scale, and cover changes`() {
        val nowMs = 1_765_000_000_000L
        val targetMs = nowMs + 5L * 24L * 60L * 60L * 1000L + 3L * 60L * 60L * 1000L + 30L * 60L * 1000L + 45_000L
        val projectionA = WidgetProjection(
            paired = true,
            languageCode = "it",
            themeMode = "dark",
            skyPeriod = "night",
            discreetHomeWidgets = false,
            showFullDetailsOnLockScreen = true,
            updatedAtEpochMs = nowMs,
            countdown = CountdownSlotProjection(
                countdownId = "cd-1",
                emoji = "✈️",
                title = "Lisbona",
                location = "Aeroporto",
                targetAtEpochMs = targetMs,
                hasCoverThumbnail = true,
            ),
        )
        val projectionB = projectionA.copy(updatedAtEpochMs = nowMs + 15_000L)

        val fpA = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            horizontalOffsetPercent = 50,
            cardShape = LockScreenLayoutCalculator.CardShape.CARD,
            scalePercent = 100,
        )
        val fpB = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionB,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs + 15_000L,
            horizontalOffsetPercent = 50,
            cardShape = LockScreenLayoutCalculator.CardShape.CARD,
            scalePercent = 100,
        )
        assertEquals(fpA, fpB)

        val fpOffsetYChanged = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 65,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
        )
        assertNotEquals(fpA, fpOffsetYChanged)

        val fpOffsetXChanged = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            horizontalOffsetPercent = 20,
        )
        assertNotEquals(fpA, fpOffsetXChanged)

        val fpShapeChanged = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            cardShape = LockScreenLayoutCalculator.CardShape.CIRCLE,
        )
        assertNotEquals(fpA, fpShapeChanged)

        val fpScaleChanged = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            scalePercent = 85,
        )
        assertNotEquals(fpA, fpScaleChanged)

        val fpCoverChanged = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "def456",
            nowMs = nowMs,
        )
        assertNotEquals(fpA, fpCoverChanged)

        // Cardless shape is slimmer than wide card and tracks partner initial only in full mode.
        val wideCardBounds = LockScreenLayoutCalculator.computeCardBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 58,
            discreet = false,
            shape = LockScreenLayoutCalculator.CardShape.CARD,
        )
        val cardlessBounds = LockScreenLayoutCalculator.computeCardBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 58,
            discreet = false,
            shape = LockScreenLayoutCalculator.CardShape.CARDLESS,
        )
        assertTrue(cardlessBounds.height < wideCardBounds.height)

        val fpCardlessFullA = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA.copy(partnerInitial = "A"),
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            cardShape = LockScreenLayoutCalculator.CardShape.CARDLESS,
        )
        val fpCardlessFullB = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA.copy(partnerInitial = "M"),
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            cardShape = LockScreenLayoutCalculator.CardShape.CARDLESS,
        )
        assertNotEquals(fpCardlessFullA, fpCardlessFullB)

        val fpCardlessDiscreetA = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA.copy(showFullDetailsOnLockScreen = false, partnerInitial = "A"),
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            cardShape = LockScreenLayoutCalculator.CardShape.CARDLESS,
        )
        val fpCardlessDiscreetB = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA.copy(showFullDetailsOnLockScreen = false, partnerInitial = "M"),
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
            cardShape = LockScreenLayoutCalculator.CardShape.CARDLESS,
        )
        assertEquals(fpCardlessDiscreetA, fpCardlessDiscreetB)
    }

    @Test
    fun `scale 50 produces strictly smaller bounds than 75 across all shapes and drawing`() {
        for (shape in LockScreenLayoutCalculator.CardShape.entries) {
            val small = LockScreenLayoutCalculator.computeCardBounds(
                canvasWidth = 1080,
                canvasHeight = 2400,
                offsetPercent = 58,
                discreet = false,
                shape = shape,
                scalePercent = 50,
            )
            val previousMin = LockScreenLayoutCalculator.computeCardBounds(
                canvasWidth = 1080,
                canvasHeight = 2400,
                offsetPercent = 58,
                discreet = false,
                shape = shape,
                scalePercent = 75,
            )
            assertTrue(small.width < previousMin.width)
            assertTrue(small.height < previousMin.height)
        }

        val smallDrawing = LockScreenLayoutCalculator.computeDrawingBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 76,
            discreet = false,
            shape = LockScreenLayoutCalculator.CardShape.CARD,
            scalePercent = 50,
        )
        val previousMinDrawing = LockScreenLayoutCalculator.computeDrawingBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 76,
            discreet = false,
            shape = LockScreenLayoutCalculator.CardShape.CARD,
            scalePercent = 75,
        )
        assertTrue(smallDrawing.width < previousMinDrawing.width)
        assertTrue(smallDrawing.height < previousMinDrawing.height)
    }
}
