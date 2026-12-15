package com.vectevo.deep_sky.platform.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.concurrent.Executors

/**
 * Refreshes Countdown widgets, tick alarms, and opted-in `FLAG_LOCK` wallpaper on
 * reboot, app update, clock/timezone changes, and locale switches (`S5b-AND-01`, `ADR-0015`).
 */
class WidgetRefreshReceiver : BroadcastReceiver() {

    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != Intent.ACTION_TIME_CHANGED &&
            action != Intent.ACTION_TIMEZONE_CHANGED &&
            action != Intent.ACTION_LOCALE_CHANGED
        ) {
            return
        }
        val appCtx = context.applicationContext
        val pendingResult = goAsync()
        executor.execute {
            try {
                val coordinator = HomeWidgetCoordinator(appCtx)
                coordinator.refreshAllWidgetsAndRescheduleTick()
                if (coordinator.isLockScreenWallpaperEnabled()) {
                    runCatching {
                        LockScreenWallpaperCoordinator(appCtx).composeAndApplyIfEnabled()
                    }
                }
            } finally {
                pendingResult.finish()
            }
        }
    }
}
