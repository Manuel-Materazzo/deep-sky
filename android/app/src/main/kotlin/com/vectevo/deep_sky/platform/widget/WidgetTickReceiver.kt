package com.vectevo.deep_sky.platform.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.concurrent.Executors

/**
 * Internal `AlarmManager` tick receiver (`exported="false"`) that updates Countdown widgets
 * and opted-in `FLAG_LOCK` wallpaper without starting Flutter (`S5b-AND-01`, `ADR-0015`).
 */
class WidgetTickReceiver : BroadcastReceiver() {

    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != HomeWidgetCoordinator.ACTION_WIDGET_TICK) {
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
