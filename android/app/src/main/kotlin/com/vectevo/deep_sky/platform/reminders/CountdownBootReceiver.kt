package com.vectevo.deep_sky.platform.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Reschedules future on-device Countdown reminders after reboot or app update (`S5-AND-01`, `ADR-0014`).
 */
class CountdownBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            CountdownReminderCoordinator(context).rescheduleAllFromStorage()
        }
    }
}
