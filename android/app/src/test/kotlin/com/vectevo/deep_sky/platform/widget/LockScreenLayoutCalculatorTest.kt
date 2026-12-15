package com.vectevo.deep_sky.platform.widget

import org.junit.Assert.assertEquals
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
}
