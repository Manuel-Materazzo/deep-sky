package com.vectevo.deep_sky.platform.widget

import kotlin.math.max

/**
 * Pure-Kotlin formatting, privacy, layout-bucket, and tick-scheduling logic for
 * the Countdown widget (`S5b-AND-01`, `S5b-QA-01`, `S-02`, `ADR-0015`).
 *
 * Kept free of Android framework dependencies so it runs directly in JVM unit tests.
 */
object CountdownWidgetFormatter {

    const val CELEBRATORY_WINDOW_MS: Long = 24L * 60L * 60L * 1000L
    const val ONE_MINUTE_MS: Long = 60L * 1000L
    const val FIFTEEN_MINUTES_MS: Long = 15L * 60L * 1000L
    const val ONE_HOUR_MS: Long = 60L * 60L * 1000L

    enum class CountdownPhase {
        UPCOMING,
        CELEBRATORY,
        EXPIRED,
    }

    enum class WidgetLayoutBucket {
        COMPACT_1X2,
        STRIP_1X4,
        SQUARE_2X2,
        WIDE_4X2,
    }

    fun classifyPhase(targetAtEpochMs: Long, nowMs: Long): CountdownPhase {
        val diff = targetAtEpochMs - nowMs
        if (diff > 0L) {
            return CountdownPhase.UPCOMING
        }
        val elapsed = -diff
        return if (elapsed <= CELEBRATORY_WINDOW_MS) {
            CountdownPhase.CELEBRATORY
        } else {
            CountdownPhase.EXPIRED
        }
    }

    fun resolveLayoutBucket(minWidthDp: Int, minHeightDp: Int): WidgetLayoutBucket {
        val isShort = minHeightDp in 1..95
        val isWide = minWidthDp >= 210 || minWidthDp == 0
        return when {
            isShort && isWide -> WidgetLayoutBucket.STRIP_1X4
            isShort -> WidgetLayoutBucket.COMPACT_1X2
            isWide -> WidgetLayoutBucket.WIDE_4X2
            else -> WidgetLayoutBucket.SQUARE_2X2
        }
    }

    /**
     * Resolves whether discreet privacy mode applies (`S-02`, `ADR-0015`):
     * - Lock screen (`isKeyguard = true`) defaults to discreet ON unless explicitly opted in.
     * - Home screen (`isKeyguard = false`) defaults to full details unless `discreetHomeWidgets` is true.
     */
    fun resolveDiscreet(
        isKeyguard: Boolean,
        discreetHomeWidgets: Boolean,
        showFullDetailsOnLockScreen: Boolean,
    ): Boolean {
        return if (isKeyguard) {
            !showFullDetailsOnLockScreen
        } else {
            discreetHomeWidgets
        }
    }

    /**
     * Formats remaining time in Italian or English (`N-07`, `ADR-0015`, `R5b-11`):
     * - `>= 24h`: hides minutes so hourly refreshes never show stale minutes
     *   (`3g • 14h` / `3d • 14h`, or compact `3g 14h` / `3d 14h`).
     * - `1h..24h`: `4h • 18m` / `4h 18m`.
     * - `< 1h`: `12m`.
     * - `<= 0`: `Ora ✨` / `Now ✨`.
     */
    fun formatRemaining(
        remainingMs: Long,
        languageCode: String,
        compact: Boolean = false,
    ): String {
        val isIt = languageCode.lowercase() == "it"
        if (remainingMs <= 0L) {
            return if (isIt) "Ora ✨" else "Now ✨"
        }
        val totalMinutes = max(1L, remainingMs / ONE_MINUTE_MS)
        val totalHours = totalMinutes / 60L
        val days = totalHours / 24L
        val hours = totalHours % 24L
        val minutes = totalMinutes % 60L
        val dayUnit = if (isIt) "g" else "d"
        if (compact) {
            return when {
                days > 0L -> "${days}${dayUnit} ${hours}h"
                hours > 0L -> "${hours}h ${minutes}m"
                else -> "${totalMinutes}m"
            }
        }
        return when {
            days > 0L -> "${days}${dayUnit} • ${hours}h"
            hours > 0L -> "${hours}h • ${minutes}m"
            else -> "${totalMinutes}m"
        }
    }

    /**
     * Quantizes the timestamp used for `FLAG_LOCK` wallpaper rendering so Android 12+
     * Material You / Monet Activity recreations are not triggered every minute during
     * the final hour (`R5b-11`).
     * - `>= 24h` away: rounded down to the hour
     * - `1h..24h` away: rounded down to 15-minute buckets
     * - `< 1h` away (upcoming): rounded down to 15-minute buckets (at most 4 updates/hr)
     * - `<= 0`: exact `nowMs` so the celebratory state switches immediately
     */
    fun quantizeWallpaperTimestampMs(targetAtEpochMs: Long?, nowMs: Long): Long {
        if (targetAtEpochMs == null) {
            return nowMs
        }
        val remaining = targetAtEpochMs - nowMs
        if (remaining <= 0L) {
            return nowMs
        }
        return when {
            remaining > CELEBRATORY_WINDOW_MS -> (nowMs / ONE_HOUR_MS) * ONE_HOUR_MS
            else -> (nowMs / FIFTEEN_MINUTES_MS) * FIFTEEN_MINUTES_MS
        }
    }

    /**
     * Computes the next on-device refresh tick epoch (`ADR-0015`) without spinning up Flutter:
     * - `> 24h` away: hourly tick (clamped not to overshoot `target - 24h`)
     * - `1h..24h` away: 15-minute tick (clamped not to overshoot `target - 1h`)
     * - `< 1h` away: minute-aligned tick (clamped to `targetAtEpochMs`)
     * - Celebratory (`<= 24h` past target): exact `+24h` expiration boundary
     * - Expired (`> 24h` past target): `null` (no alarm needed)
     */
    fun computeNextTickEpochMs(targetAtEpochMs: Long, nowMs: Long): Long? {
        return when (classifyPhase(targetAtEpochMs, nowMs)) {
            CountdownPhase.EXPIRED -> null
            CountdownPhase.CELEBRATORY -> targetAtEpochMs + CELEBRATORY_WINDOW_MS
            CountdownPhase.UPCOMING -> {
                val remaining = targetAtEpochMs - nowMs
                when {
                    remaining > CELEBRATORY_WINDOW_MS -> {
                        val nextHour = nowMs + ONE_HOUR_MS
                        val dayBoundary = targetAtEpochMs - CELEBRATORY_WINDOW_MS
                        minOf(nextHour, dayBoundary)
                    }
                    remaining > ONE_HOUR_MS -> {
                        val nextQuarter = nowMs + FIFTEEN_MINUTES_MS
                        val hourBoundary = targetAtEpochMs - ONE_HOUR_MS
                        minOf(nextQuarter, hourBoundary)
                    }
                    else -> {
                        val nextMin = ((nowMs / ONE_MINUTE_MS) + 1L) * ONE_MINUTE_MS
                        minOf(nextMin, targetAtEpochMs)
                    }
                }
            }
        }
    }
}
