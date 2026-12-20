package com.vectevo.deep_sky.platform.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LockScreenLayoutCalculatorTest {

    @Test
    fun `clampOffsetPercent keeps card clear of top clock and bottom shortcuts`() {
        assertEquals(
            LockScreenLayoutCalculator.MIN_OFFSET_PERCENT,
            LockScreenLayoutCalculator.clampOffsetPercent(-10),
        )
        assertEquals(
            LockScreenLayoutCalculator.MAX_OFFSET_PERCENT,
            LockScreenLayoutCalculator.clampOffsetPercent(99),
        )
        assertEquals(58, LockScreenLayoutCalculator.clampOffsetPercent(58))
    }

    @Test
    fun `computeCardBounds stays within canvas bounds across aspect ratios`() {
        val sizes = listOf(1080 to 2400, 1440 to 3200, 720 to 1280)
        for ((w, h) in sizes) {
            for (discreet in listOf(true, false)) {
                for (pct in listOf(0, 20, 58, 82, 100)) {
                    val bounds = LockScreenLayoutCalculator.computeCardBounds(w, h, pct, discreet)
                    assertTrue(bounds.left > 0f)
                    assertTrue(bounds.right < w.toFloat())
                    assertTrue(bounds.top >= h * 0.15f)
                    assertTrue(bounds.bottom <= h * 0.87f)
                    assertTrue(bounds.width > 0f && bounds.height > 0f)
                    assertTrue(bounds.cornerRadius >= 18f)
                }
            }
        }
    }

    @Test
    fun `computeRenderFingerprint is stable across repeated syncs in same display bucket`() {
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
        )
        assertEquals(fpA, fpB)

        val fpOffsetChanged = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = projectionA,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = HomeWidgetCoordinator.BACKDROP_SKY,
            offsetPercent = 65,
            basePhotoHash = "none",
            coverThumbnailHash = "abc123",
            nowMs = nowMs,
        )
        assertNotEquals(fpA, fpOffsetChanged)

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
    }
}
