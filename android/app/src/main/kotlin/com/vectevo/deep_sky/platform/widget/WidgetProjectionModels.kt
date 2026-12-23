package com.vectevo.deep_sky.platform.widget

import org.json.JSONObject

/**
 * Versioned (`schemaVersion = 1`) local widget & lock-screen projection contract
 * (`ADR-0015`, `S-01`, `S-02`, `PD-19`).
 *
 * Strictly forbids storing countdown todos, notes, recovery keys, or session tokens.
 */
data class CountdownSlotProjection(
    val countdownId: String,
    val emoji: String,
    val title: String?,
    val location: String?,
    val targetAtEpochMs: Long,
    val hasCoverThumbnail: Boolean,
) {
    fun toJson(discreetOnly: Boolean): JSONObject {
        return JSONObject().apply {
            put("countdownId", countdownId)
            put("emoji", if (discreetOnly) "✨" else emoji)
            if (!discreetOnly && !title.isNullOrBlank()) {
                put("title", title)
            }
            if (!discreetOnly && !location.isNullOrBlank()) {
                put("location", location)
            }
            put("targetAtEpochMs", targetAtEpochMs)
            put("hasCoverThumbnail", !discreetOnly && hasCoverThumbnail)
        }
    }

    companion object {
        fun fromJson(obj: JSONObject?, discreetOnly: Boolean): CountdownSlotProjection? {
            if (obj == null) return null
            val id = obj.optString("countdownId", "").trim()
            val targetMs = obj.optLong("targetAtEpochMs", 0L)
            if (id.isEmpty() || targetMs <= 0L) return null
            val rawEmoji = obj.optString("emoji", "✨").trim().ifEmpty { "✨" }
            val rawTitle = obj.optString("title", "").trim().ifEmpty { null }
            val rawLocation = obj.optString("location", "").trim().ifEmpty { null }
            val hasCover = obj.optBoolean("hasCoverThumbnail", false)
            return CountdownSlotProjection(
                countdownId = id,
                emoji = if (discreetOnly) "✨" else rawEmoji,
                title = if (discreetOnly) null else rawTitle,
                location = if (discreetOnly) null else rawLocation,
                targetAtEpochMs = targetMs,
                hasCoverThumbnail = !discreetOnly && hasCover,
            )
        }
    }
}

/**
 * Additive Drawing slot projection (`ADR-0016`, `F-05`, `F-13`, `S-01`, `S-02`).
 *
 * Strictly omits title, latestNote, authorInitial, and preview artwork when discreet.
 */
data class DrawingSlotProjection(
    val drawingId: String,
    val isMyTurn: Boolean,
    val turnCount: Int,
    val updatedAtEpochMs: Long,
    val hasPreviewImage: Boolean,
    val title: String? = null,
    val latestNote: String? = null,
    val authorInitial: String? = null,
) {
    fun toJson(discreetOnly: Boolean): JSONObject {
        return JSONObject().apply {
            put("drawingId", drawingId)
            put("isMyTurn", isMyTurn)
            put("turnCount", turnCount)
            put("updatedAtEpochMs", updatedAtEpochMs)
            put("hasPreviewImage", !discreetOnly && hasPreviewImage)
            if (!discreetOnly && !title.isNullOrBlank()) {
                put("title", title)
            }
            if (!discreetOnly && !latestNote.isNullOrBlank()) {
                put("latestNote", latestNote)
            }
            val safeInitial = WidgetProjection.sanitizePartnerInitial(authorInitial)
            if (!discreetOnly && safeInitial != null) {
                put("authorInitial", safeInitial)
            }
        }
    }

    companion object {
        fun fromJson(obj: JSONObject?, discreetOnly: Boolean): DrawingSlotProjection? {
            if (obj == null) return null
            val id = obj.optString("drawingId", "").trim()
            if (id.isEmpty()) return null
            return DrawingSlotProjection(
                drawingId = id,
                isMyTurn = obj.optBoolean("isMyTurn", true),
                turnCount = obj.optInt("turnCount", 1).coerceAtLeast(1),
                updatedAtEpochMs = obj.optLong("updatedAtEpochMs", 0L),
                hasPreviewImage = !discreetOnly && obj.optBoolean("hasPreviewImage", false),
                title = if (discreetOnly) null else obj.optString("title", "").trim().ifEmpty { null },
                latestNote = if (discreetOnly) null else obj.optString("latestNote", "").trim().ifEmpty { null },
                authorInitial = if (discreetOnly) null else WidgetProjection.sanitizePartnerInitial(obj.optString("authorInitial", "")),
            )
        }
    }
}

data class WidgetProjection(
    val schemaVersion: Int = CURRENT_SCHEMA_VERSION,
    val paired: Boolean = false,
    val languageCode: String = "it",
    val themeMode: String = "dark",
    val skyPeriod: String = "night",
    val discreetHomeWidgets: Boolean = false,
    val showFullDetailsOnLockScreen: Boolean = false,
    val updatedAtEpochMs: Long = 0L,
    val partnerInitial: String? = null,
    val countdown: CountdownSlotProjection? = null,
    val drawing: DrawingSlotProjection? = null,
) {
    val isDiscreetOnly: Boolean
        get() = discreetHomeWidgets && !showFullDetailsOnLockScreen

    fun toJson(): JSONObject {
        val discreetOnly = isDiscreetOnly
        return JSONObject().apply {
            put("schemaVersion", schemaVersion)
            put("paired", paired)
            put("languageCode", languageCode)
            put("themeMode", themeMode)
            put("skyPeriod", skyPeriod)
            put("discreetHomeWidgets", discreetHomeWidgets)
            put("showFullDetailsOnLockScreen", showFullDetailsOnLockScreen)
            put("updatedAtEpochMs", updatedAtEpochMs)
            val safeInitial = sanitizePartnerInitial(partnerInitial)
            if (paired && !discreetOnly && safeInitial != null) {
                put("partnerInitial", safeInitial)
            }
            val slotsObj = JSONObject()
            if (paired && countdown != null) {
                slotsObj.put("countdown", countdown.toJson(discreetOnly))
            }
            if (paired && drawing != null) {
                slotsObj.put("drawing", drawing.toJson(discreetOnly))
            }
            put("slots", slotsObj)
        }
    }

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1

        fun sanitizePartnerInitial(raw: String?): String? {
            val trimmed = raw?.trim().orEmpty()
            if (trimmed.isEmpty()) return null
            val cp = trimmed.codePointAt(0)
            val ch = String(Character.toChars(cp)).trim()
            return ch.takeIf { it.isNotEmpty() }?.uppercase()
        }

        fun unpaired(languageCode: String = "it", themeMode: String = "dark"): WidgetProjection =
            WidgetProjection(
                schemaVersion = CURRENT_SCHEMA_VERSION,
                paired = false,
                languageCode = if (languageCode == "en") "en" else "it",
                themeMode = if (themeMode == "light") "light" else "dark",
            )

        fun fromMap(map: Map<*, *>): WidgetProjection {
            val schema = (map["schemaVersion"] as? Number)?.toInt() ?: CURRENT_SCHEMA_VERSION
            val paired = map["paired"] as? Boolean ?: false
            val langRaw = (map["languageCode"] as? String)?.trim()?.lowercase()
            val lang = if (langRaw == "en") "en" else "it"
            val themeRaw = (map["themeMode"] as? String)?.trim()?.lowercase()
            val theme = if (themeRaw == "light") "light" else "dark"
            val skyRaw = (map["skyPeriod"] as? String)?.trim()?.lowercase()
            val sky = when (skyRaw) {
                "day", "twilight", "night" -> skyRaw
                else -> "night"
            }
            val discreetHome = map["discreetHomeWidgets"] as? Boolean ?: false
            val showLockFull = map["showFullDetailsOnLockScreen"] as? Boolean ?: false
            val discreetOnly = discreetHome && !showLockFull
            val updatedAt = (map["updatedAtEpochMs"] as? Number)?.toLong() ?: 0L
            val partnerInitial = if (paired && !discreetOnly) {
                sanitizePartnerInitial(map["partnerInitial"] as? String)
            } else {
                null
            }

            val slotsMap = map["slots"] as? Map<*, *>
            val cdMap = slotsMap?.get("countdown") as? Map<*, *>
            val countdown = if (paired && cdMap != null) {
                val id = (cdMap["countdownId"] as? String)?.trim().orEmpty()
                val targetMs = (cdMap["targetAtEpochMs"] as? Number)?.toLong() ?: 0L
                if (id.isNotEmpty() && targetMs > 0L) {
                    val emoji = (cdMap["emoji"] as? String)?.trim().orEmpty().ifEmpty { "✨" }
                    val title = (cdMap["title"] as? String)?.trim().orEmpty().ifEmpty { null }
                    val location = (cdMap["location"] as? String)?.trim().orEmpty().ifEmpty { null }
                    val hasCover = cdMap["hasCoverThumbnail"] as? Boolean ?: false
                    CountdownSlotProjection(
                        countdownId = id,
                        emoji = if (discreetOnly) "✨" else emoji,
                        title = if (discreetOnly) null else title,
                        location = if (discreetOnly) null else location,
                        targetAtEpochMs = targetMs,
                        hasCoverThumbnail = !discreetOnly && hasCover,
                    )
                } else {
                    null
                }
            } else {
                null
            }

            val drMap = slotsMap?.get("drawing") as? Map<*, *>
            val drawing = if (paired && drMap != null) {
                val id = (drMap["drawingId"] as? String)?.trim().orEmpty()
                if (id.isNotEmpty()) {
                    DrawingSlotProjection(
                        drawingId = id,
                        isMyTurn = drMap["isMyTurn"] as? Boolean ?: true,
                        turnCount = ((drMap["turnCount"] as? Number)?.toInt() ?: 1).coerceAtLeast(1),
                        updatedAtEpochMs = (drMap["updatedAtEpochMs"] as? Number)?.toLong() ?: 0L,
                        hasPreviewImage = !discreetOnly && (drMap["hasPreviewImage"] as? Boolean ?: false),
                        title = if (discreetOnly) null else (drMap["title"] as? String)?.trim()?.ifEmpty { null },
                        latestNote = if (discreetOnly) null else (drMap["latestNote"] as? String)?.trim()?.ifEmpty { null },
                        authorInitial = if (discreetOnly) null else sanitizePartnerInitial(drMap["authorInitial"] as? String),
                    )
                } else {
                    null
                }
            } else {
                null
            }

            return WidgetProjection(
                schemaVersion = schema,
                paired = paired,
                languageCode = lang,
                themeMode = theme,
                skyPeriod = sky,
                discreetHomeWidgets = discreetHome,
                showFullDetailsOnLockScreen = showLockFull,
                updatedAtEpochMs = updatedAt,
                partnerInitial = partnerInitial,
                countdown = countdown,
                drawing = drawing,
            )
        }

        fun fromJsonString(raw: String?): WidgetProjection {
            if (raw.isNullOrBlank()) return unpaired()
            return runCatching {
                val obj = JSONObject(raw)
                val schema = obj.optInt("schemaVersion", CURRENT_SCHEMA_VERSION)
                val paired = obj.optBoolean("paired", false)
                val lang = if (obj.optString("languageCode", "it") == "en") "en" else "it"
                val theme = if (obj.optString("themeMode", "dark") == "light") "light" else "dark"
                val sky = when (obj.optString("skyPeriod", "night")) {
                    "day", "twilight", "night" -> obj.optString("skyPeriod", "night")
                    else -> "night"
                }
                val discreetHome = obj.optBoolean("discreetHomeWidgets", false)
                val showLockFull = obj.optBoolean("showFullDetailsOnLockScreen", false)
                val discreetOnly = discreetHome && !showLockFull
                val updatedAt = obj.optLong("updatedAtEpochMs", 0L)
                val partnerInitial = if (paired && !discreetOnly) {
                    sanitizePartnerInitial(obj.optString("partnerInitial", ""))
                } else {
                    null
                }
                val slotsObj = obj.optJSONObject("slots")
                val countdown = if (paired) {
                    CountdownSlotProjection.fromJson(
                        slotsObj?.optJSONObject("countdown"),
                        discreetOnly = discreetOnly,
                    )
                } else {
                    null
                }
                val drawing = if (paired) {
                    DrawingSlotProjection.fromJson(
                        slotsObj?.optJSONObject("drawing"),
                        discreetOnly = discreetOnly,
                    )
                } else {
                    null
                }
                WidgetProjection(
                    schemaVersion = schema,
                    paired = paired,
                    languageCode = lang,
                    themeMode = theme,
                    skyPeriod = sky,
                    discreetHomeWidgets = discreetHome,
                    showFullDetailsOnLockScreen = showLockFull,
                    updatedAtEpochMs = updatedAt,
                    partnerInitial = partnerInitial,
                    countdown = countdown,
                    drawing = drawing,
                )
            }.getOrElse { unpaired() }
        }
    }
}
