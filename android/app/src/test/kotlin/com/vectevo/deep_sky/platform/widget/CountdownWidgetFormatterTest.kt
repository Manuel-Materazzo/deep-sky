package com.vectevo.deep_sky.platform.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CountdownWidgetFormatterTest {

    @Test
    fun `formatRemaining supports IT and EN across days hours minutes and compact mode`() {
        val threeDays = (3L * 24 + 14) * 60 * 60 * 1000L + 25 * 60 * 1000L
        // R5b-11: Above 24h, minutes are omitted so hourly refreshes never show stale minutes.
        assertEquals("3g • 14h", CountdownWidgetFormatter.formatRemaining(threeDays, "it"))
        assertEquals("3d • 14h", CountdownWidgetFormatter.formatRemaining(threeDays, "en"))
        assertEquals("3g 14h", CountdownWidgetFormatter.formatRemaining(threeDays, "it", compact = true))
        assertEquals("3d 14h", CountdownWidgetFormatter.formatRemaining(threeDays, "en", compact = true))

        val fourHours = 4L * 60 * 60 * 1000L + 18 * 60 * 1000L
        assertEquals("4h • 18m", CountdownWidgetFormatter.formatRemaining(fourHours, "it"))
        assertEquals("4h 18m", CountdownWidgetFormatter.formatRemaining(fourHours, "en", compact = true))

        val twelveMin = 12L * 60 * 1000L
        assertEquals("12m", CountdownWidgetFormatter.formatRemaining(twelveMin, "it"))
        assertEquals("1m", CountdownWidgetFormatter.formatRemaining(15_000L, "en"))
        assertEquals("Ora ✨", CountdownWidgetFormatter.formatRemaining(0L, "it"))
        assertEquals("Now ✨", CountdownWidgetFormatter.formatRemaining(-1000L, "en"))
    }

    @Test
    fun `classifyPhase handles upcoming celebratory and expired boundaries`() {
        val target = 1_797_000_000_000L
        assertEquals(
            CountdownWidgetFormatter.CountdownPhase.UPCOMING,
            CountdownWidgetFormatter.classifyPhase(target, target - 1_000L),
        )
        assertEquals(
            CountdownWidgetFormatter.CountdownPhase.CELEBRATORY,
            CountdownWidgetFormatter.classifyPhase(target, target),
        )
        assertEquals(
            CountdownWidgetFormatter.CountdownPhase.CELEBRATORY,
            CountdownWidgetFormatter.classifyPhase(
                target,
                target + CountdownWidgetFormatter.CELEBRATORY_WINDOW_MS,
            ),
        )
        assertEquals(
            CountdownWidgetFormatter.CountdownPhase.EXPIRED,
            CountdownWidgetFormatter.classifyPhase(
                target,
                target + CountdownWidgetFormatter.CELEBRATORY_WINDOW_MS + 1L,
            ),
        )
    }

    @Test
    fun `resolveDiscreet defaults keyguard to discreet and home to full`() {
        assertTrue(
            CountdownWidgetFormatter.resolveDiscreet(
                isKeyguard = true,
                discreetHomeWidgets = false,
                showFullDetailsOnLockScreen = false,
            ),
        )
        assertFalse(
            CountdownWidgetFormatter.resolveDiscreet(
                isKeyguard = true,
                discreetHomeWidgets = true,
                showFullDetailsOnLockScreen = true,
            ),
        )
        assertFalse(
            CountdownWidgetFormatter.resolveDiscreet(
                isKeyguard = false,
                discreetHomeWidgets = false,
                showFullDetailsOnLockScreen = false,
            ),
        )
        assertTrue(
            CountdownWidgetFormatter.resolveDiscreet(
                isKeyguard = false,
                discreetHomeWidgets = true,
                showFullDetailsOnLockScreen = false,
            ),
        )
    }

    @Test
    fun `resolveLayoutBucket picks expected widget size buckets`() {
        assertEquals(
            CountdownWidgetFormatter.WidgetLayoutBucket.WIDE_4X2,
            CountdownWidgetFormatter.resolveLayoutBucket(250, 120),
        )
        assertEquals(
            CountdownWidgetFormatter.WidgetLayoutBucket.SQUARE_2X2,
            CountdownWidgetFormatter.resolveLayoutBucket(140, 140),
        )
        assertEquals(
            CountdownWidgetFormatter.WidgetLayoutBucket.STRIP_1X4,
            CountdownWidgetFormatter.resolveLayoutBucket(250, 60),
        )
        assertEquals(
            CountdownWidgetFormatter.WidgetLayoutBucket.COMPACT_1X2,
            CountdownWidgetFormatter.resolveLayoutBucket(140, 60),
        )
    }

    @Test
    fun `computeNextTickEpochMs schedules hourly quarter-hourly minute and celebratory expiration`() {
        val target = 1_797_000_000_000L
        val farNow = target - (30L * CountdownWidgetFormatter.ONE_HOUR_MS)
        assertEquals(
            farNow + CountdownWidgetFormatter.ONE_HOUR_MS,
            CountdownWidgetFormatter.computeNextTickEpochMs(target, farNow),
        )

        val midNow = target - (5L * CountdownWidgetFormatter.ONE_HOUR_MS)
        assertEquals(
            midNow + CountdownWidgetFormatter.FIFTEEN_MINUTES_MS,
            CountdownWidgetFormatter.computeNextTickEpochMs(target, midNow),
        )

        val nearNow = target - 90_000L
        val nextTick = CountdownWidgetFormatter.computeNextTickEpochMs(target, nearNow)!!
        assertTrue(nextTick > nearNow && nextTick <= target)

        val celebratoryNow = target + 10_000L
        assertEquals(
            target + CountdownWidgetFormatter.CELEBRATORY_WINDOW_MS,
            CountdownWidgetFormatter.computeNextTickEpochMs(target, celebratoryNow),
        )

        val expiredNow = target + CountdownWidgetFormatter.CELEBRATORY_WINDOW_MS + 10_000L
        assertNull(CountdownWidgetFormatter.computeNextTickEpochMs(target, expiredNow))
    }

    @Test
    fun `quantizeWallpaperTimestampMs caps lock-screen redraws in final hour`() {
        val target = 1_797_000_000_000L
        val farNow = target - (30L * CountdownWidgetFormatter.ONE_HOUR_MS) + 123_000L
        val farQ = CountdownWidgetFormatter.quantizeWallpaperTimestampMs(target, farNow)
        assertEquals((farNow / CountdownWidgetFormatter.ONE_HOUR_MS) * CountdownWidgetFormatter.ONE_HOUR_MS, farQ)

        val lastHourA = target - 28 * CountdownWidgetFormatter.ONE_MINUTE_MS
        val lastHourB = target - 27 * CountdownWidgetFormatter.ONE_MINUTE_MS
        assertEquals(
            CountdownWidgetFormatter.quantizeWallpaperTimestampMs(target, lastHourA),
            CountdownWidgetFormatter.quantizeWallpaperTimestampMs(target, lastHourB),
        )

        val reached = target + 500L
        assertEquals(reached, CountdownWidgetFormatter.quantizeWallpaperTimestampMs(target, reached))
    }
}
