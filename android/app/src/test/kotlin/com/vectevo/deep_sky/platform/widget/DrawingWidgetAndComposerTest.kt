package com.vectevo.deep_sky.platform.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DrawingWidgetAndComposerTest {

    @Test
    fun drawingProjectionRedactsFieldsWhenDiscreetOnly() {
        val raw = mapOf(
            "schemaVersion" to 1,
            "paired" to true,
            "languageCode" to "it",
            "themeMode" to "dark",
            "skyPeriod" to "night",
            "discreetHomeWidgets" to true,
            "showFullDetailsOnLockScreen" to false,
            "updatedAtEpochMs" to 1766524800000L,
            "slots" to mapOf(
                "drawing" to mapOf(
                    "drawingId" to "draw-1",
                    "isMyTurn" to true,
                    "turnCount" to 3,
                    "updatedAtEpochMs" to 1766524800000L,
                    "hasPreviewImage" to true,
                    "title" to "La nostra casetta",
                    "latestNote" to "Ti ho lasciato una lucciola",
                    "authorInitial" to "A",
                ),
            ),
        )
        val projection = WidgetProjection.fromMap(raw)
        assertTrue(projection.isDiscreetOnly)
        assertTrue(projection.drawing != null)
        assertNull(projection.drawing?.title)
        assertNull(projection.drawing?.latestNote)
        assertNull(projection.drawing?.authorInitial)
        assertFalse(projection.drawing!!.hasPreviewImage)
    }

    @Test
    fun drawingBoundsStayWithinSafeArea() {
        val bounds = LockScreenLayoutCalculator.computeDrawingBounds(
            canvasWidth = 1080,
            canvasHeight = 2400,
            offsetPercent = 76,
            discreet = false,
            horizontalOffsetPercent = 50,
            shape = LockScreenLayoutCalculator.CardShape.CARDLESS,
            scalePercent = 100,
        )
        assertEquals(LockScreenLayoutCalculator.CardShape.CARDLESS, bounds.shape)
        assertTrue(bounds.left >= bounds.safeLeft)
        assertTrue(bounds.right <= bounds.safeRight)
        assertTrue(bounds.top >= bounds.safeTop)
        assertTrue(bounds.bottom <= bounds.safeBottom)
    }

    @Test
    fun fingerprintChangesWhenDrawingSlotOrToggleChanges() {
        val proj = WidgetProjection(
            paired = true,
            languageCode = "it",
            themeMode = "dark",
            skyPeriod = "night",
            showFullDetailsOnLockScreen = true,
            drawing = DrawingSlotProjection(
                drawingId = "draw-1",
                isMyTurn = true,
                turnCount = 2,
                updatedAtEpochMs = 1766524800000L,
                hasPreviewImage = true,
                title = "Casetta",
                latestNote = "Ciao",
                authorInitial = "A",
            ),
        )
        val fpOff = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = proj,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = "sky",
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "none",
            nowMs = 1766524800000L,
            countdownEnabled = true,
            drawingEnabled = false,
        )
        val fpOn = LockScreenWallpaperCoordinator.computeRenderFingerprint(
            projection = proj,
            canvasWidth = 1080,
            canvasHeight = 2400,
            backdropMode = "sky",
            offsetPercent = 58,
            basePhotoHash = "none",
            coverThumbnailHash = "none",
            nowMs = 1766524800000L,
            countdownEnabled = true,
            drawingEnabled = true,
            drawingPreviewHash = "abc123",
        )
        assertNotEquals(fpOff, fpOn)
    }
}
