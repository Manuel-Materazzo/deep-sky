package com.vectevo.deep_sky.platform.reminders

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Schedules and reconciles strictly on-device Countdown reminders via [AlarmManager]
 * (`S5-AND-01`, `S-01`, `S-02`, `ADR-0014`).
 *
 * Privacy invariant: persists ONLY opaque `{id, triggerAtEpochMs, kind}` in SharedPreferences —
 * never countdown titles, locations, emojis, or notes.
 */
class CountdownReminderCoordinator(private val context: Context) {

    data class ReminderSpec(
        val id: String,
        val triggerAtEpochMs: Long,
        val kind: String,
    )

    companion object {
        private const val PREFS_NAME = "deep_sky_countdown_reminders"
        private const val KEY_REMINDERS_JSON = "reminders_json"
        const val KIND_DAY_BEFORE = "day_before"
        const val KIND_EVENT_TIME = "event_time"
        const val EXTRA_REMINDER_ID = "deep_sky_reminder_id"
        const val EXTRA_REMINDER_KIND = "deep_sky_reminder_kind"
        const val ACTION_COUNTDOWN_REMINDER = "com.vectevo.deep_sky.action.COUNTDOWN_REMINDER"
    }

    private val prefs by lazy {
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    private val alarmManager: AlarmManager?
        get() = context.applicationContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    fun syncReminders(incoming: List<ReminderSpec>) {
        val nowMs = System.currentTimeMillis()
        val existing = loadStored()
        val desiredById = incoming
            .asSequence()
            .filter { it.id.isNotBlank() && it.triggerAtEpochMs > nowMs }
            .filter { it.kind == KIND_DAY_BEFORE || it.kind == KIND_EVENT_TIME }
            .associateBy { it.id }

        // Cancel alarms that are no longer desired or whose trigger time changed.
        for (old in existing) {
            val next = desiredById[old.id]
            if (next == null || next.triggerAtEpochMs != old.triggerAtEpochMs || next.kind != old.kind) {
                cancelAlarm(old.id, old.kind)
            }
        }

        // Schedule all desired future reminders.
        val futureList = desiredById.values.sortedBy { it.triggerAtEpochMs }
        for (spec in futureList) {
            scheduleAlarm(spec)
        }
        saveStored(futureList)
    }

    fun cancelAll() {
        val existing = loadStored()
        for (item in existing) {
            cancelAlarm(item.id, item.kind)
        }
        prefs.edit().remove(KEY_REMINDERS_JSON).apply()
    }

    fun rescheduleAllFromStorage() {
        val nowMs = System.currentTimeMillis()
        val future = loadStored().filter { it.triggerAtEpochMs > nowMs }
        for (spec in future) {
            scheduleAlarm(spec)
        }
        saveStored(future)
    }

    fun removeFiredReminder(id: String) {
        if (id.isBlank()) return
        val remaining = loadStored().filterNot { it.id == id }
        saveStored(remaining)
    }

    private fun scheduleAlarm(spec: ReminderSpec) {
        val am = alarmManager ?: return
        val pi = buildPendingIntent(spec.id, spec.kind, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, spec.triggerAtEpochMs, pi)
        } else {
            am.set(AlarmManager.RTC_WAKEUP, spec.triggerAtEpochMs, pi)
        }
    }

    private fun cancelAlarm(id: String, kind: String) {
        val am = alarmManager ?: return
        val pi = buildPendingIntent(id, kind, PendingIntent.FLAG_NO_CREATE) ?: return
        am.cancel(pi)
        pi.cancel()
    }

    private fun buildPendingIntent(id: String, kind: String, flags: Int): PendingIntent? {
        val intent = Intent(context.applicationContext, CountdownReminderReceiver::class.java).apply {
            action = ACTION_COUNTDOWN_REMINDER
            data = Uri.parse("deepsky-reminder://$id")
            putExtra(EXTRA_REMINDER_ID, id)
            putExtra(EXTRA_REMINDER_KIND, kind)
        }
        val requestCode = stableRequestCode(id)
        return PendingIntent.getBroadcast(
            context.applicationContext,
            requestCode,
            intent,
            flags or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun loadStored(): List<ReminderSpec> {
        val raw = prefs.getString(KEY_REMINDERS_JSON, null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "").trim()
                    val triggerAt = obj.optLong("triggerAtEpochMs", 0L)
                    val kind = obj.optString("kind", "").trim()
                    if (id.isNotEmpty() && triggerAt > 0L &&
                        (kind == KIND_DAY_BEFORE || kind == KIND_EVENT_TIME)
                    ) {
                        add(ReminderSpec(id = id, triggerAtEpochMs = triggerAt, kind = kind))
                    }
                }
            }
        }.getOrDefault(emptyList())
    }

    private fun saveStored(items: List<ReminderSpec>) {
        val arr = JSONArray()
        for (item in items) {
            arr.put(
                JSONObject().apply {
                    put("id", item.id)
                    put("triggerAtEpochMs", item.triggerAtEpochMs)
                    put("kind", item.kind)
                },
            )
        }
        prefs.edit().putString(KEY_REMINDERS_JSON, arr.toString()).apply()
    }

    private fun stableRequestCode(id: String): Int {
        // Positive non-colliding range for countdown reminder PendingIntents.
        return 60000 + (id.hashCode() and 0x7FFF)
    }
}
