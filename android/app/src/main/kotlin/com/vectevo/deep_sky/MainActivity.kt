package com.vectevo.deep_sky

import android.content.Context
import android.content.Intent
import android.os.Bundle
import com.vectevo.deep_sky.platform.PlatformBridgePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache

class MainActivity : FlutterActivity() {
    companion object {
        private const val RETAINED_ENGINE_ID = "deep_sky_config_change_engine"
    }

    private var platformBridge: PlatformBridgePlugin? = null
    private var restoredRetainedEngine: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Re-apply FLAG_SECURE when Activity is recreated around the retained engine (R5b-03).
        PlatformBridgePlugin.applySecureScreen(this)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        val retained = FlutterEngineCache.getInstance().get(RETAINED_ENGINE_ID)
        if (retained != null) {
            FlutterEngineCache.getInstance().remove(RETAINED_ENGINE_ID)
            restoredRetainedEngine = true
            return retained
        }
        restoredRetainedEngine = false
        return null
    }

    override fun shouldDestroyEngineWithHost(): Boolean {
        // Android 12+ Material You / Monet dispatches CONFIG_ASSETS_PATHS when
        // WallpaperManager.setBitmap(..., FLAG_LOCK) updates the lock-screen wallpaper,
        // forcing Activity recreation that cannot be suppressed via manifest configChanges.
        // Retaining the FlutterEngine across configuration-change recreations keeps Dart state,
        // in-flight MethodChannel replies, and debug sessions intact without restarting the app.
        return !isChangingConfigurations
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val bridge = PlatformBridgePlugin(applicationContext, activity = this)
        bridge.register(flutterEngine)
        platformBridge = bridge
        if (!restoredRetainedEngine) {
            bridge.handleIntent(intent)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (isChangingConfigurations) {
            FlutterEngineCache.getInstance().put(RETAINED_ENGINE_ID, flutterEngine)
        } else {
            FlutterEngineCache.getInstance().remove(RETAINED_ENGINE_ID)
        }
        platformBridge?.detach()
        platformBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        super.onDestroy()
        platformBridge?.detach()
        platformBridge = null
    }

    override fun onResume() {
        super.onResume()
        platformBridge?.onResume()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        platformBridge?.handleIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        platformBridge?.onRequestPermissionsResult(requestCode, grantResults)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (platformBridge?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
