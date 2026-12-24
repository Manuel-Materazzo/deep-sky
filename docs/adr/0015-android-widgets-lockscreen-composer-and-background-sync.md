# ADR-0015: Android Widgets Foundation, Lock-Screen Wallpaper Composer, and Push-Triggered Background Sync

- **Status:** Accepted (`PD-11`, sponsor-confirmed 2026-12-08)
- **Date:** 2026-12-08
- **Reference IDs:** `F-13`, `F-06`, `F-16`, `P-02`, `P-07`, `S-01`, `S-02`, `S-03`, `S-05`, `N-03`, `N-07`, `V-06`, `V-07`, `AD-06`, `G5-06`, `AR-06`, `TC-01`, `TC-04`, `SEC-02`, `PD-11`, `PD-13`, `PD-19`, `ADR-0001`, `ADR-0003`, `ADR-0006`, `ADR-0007`, `ADR-0012`, `ADR-0013`, `ADR-0014`, `S5b-CTR-01`

## Context

Sprint `S3-5b` (*Intermission — Android Widgets Foundation*, `F-13`, emerged via `PD-03`) brings the couple's upcoming Countdown (`F-06`) onto the Android Home Screen and Lock Screen while establishing a reusable widget and lock-screen foundation for `S3-6` (*Turn-based drawing*) and later features.

Four constraints shape the design:
1. **Zero server changes and strict E2EE (`S-01`):** The server must remain blind to countdown titles, dates, locations, cover photos, and drawings. Widgets and lock-screen surfaces must be rendered strictly on-device from local decrypted E2EE state.
2. **Android lock-screen fragmentation:** Native `android:widgetCategory="home_screen|keyguard"` works out of the box on Android 16+ (Pixel/AOSP) and via Samsung Good Lock → LockStar, but Android ≤ 15 non-Pixel OEMs (Xiaomi, Oppo, Motorola, etc.) have no third-party lock-screen widget host. Supporting those phones cleanly now also prepares the lock-screen canvas for `S3-6` drawings.
3. **Lock-screen privacy & consent (`S-02`, `P-07`, `S-03`, `AD-06`):** Lock-screen surfaces are visible before device unlock. Intimate titles, locations, or photos must never appear on a lock screen by default, must never be forced by the partner, must stay excluded from Android Auto Backup, and must be wiped immediately on unpair or device revocation.
4. **Freshness when the app is closed without duplicating cryptography (`ADR-0012`, `G5-09`):** When the partner creates or edits a countdown (or sends a drawing in `S3-6`) while the recipient's app is killed, a data-only FCM wakeup (`ADR-0006`, `ADR-0013`) arrives in `DeepSkyFirebaseMessagingService`. Refreshing the widget or lock-screen wallpaper on demand requires E2EE sync and decryption without duplicating Ed25519 HTTP auth, XChaCha20-Poly1305, or epoch key rotation in Kotlin.

## Decision

### 1. Extensible Widget Foundation (`HomeWidgetCoordinator` & `RemoteViews`)

- **Native XML `RemoteViews` + `AppWidgetProvider`:** Widgets use standard Android `AppWidgetProvider` and XML `RemoteViews` (`minSdk = 26`..Android 16+, `ADR-0003`) rather than Jetpack Glance, avoiding Jetpack Compose compiler overhead and keeping APK size and widget-update RAM minimal.
- **Versioned projection contract (`schemaVersion = 1`):**
  `HomeWidgetCoordinator` (`android/app/src/main/kotlin/com/vectevo/deep_sky/platform/widget/HomeWidgetCoordinator.kt`) persists a single JSON projection in app-private storage (`SharedPreferences` + app-private widget thumbnail dir, both excluded from backup per `AD-06`/`G5-06`):
  ```json
  {
    "schemaVersion": 1,
    "paired": true,
    "languageCode": "it",
    "themeMode": "dark",
    "discreetHomeWidgets": false,
    "showFullDetailsOnLockScreen": false,
    "updatedAtEpochMs": 1796749200000,
    "partnerInitial": "A",
    "slots": {
      "countdown": {
        "countdownId": "...",
        "emoji": "✨",
        "title": "...",
        "location": "...",
        "targetAtEpochMs": 1797000000000,
        "hasCoverThumbnail": true
      }
    }
  }
  ```
  - `slots.countdown` is implemented in `S3-5b`; `slots.mood` and `slots.drawing` are reserved for future sprints without breaking the bridge contract (`PD-19`).
  - **Minimal-data invariant (`S-01`, `S-02`):** The projection **never** stores countdown todo items, notes, recovery keys, or session tokens. If `discreetHomeWidgets` is `true` and `showFullDetailsOnLockScreen` is `false`, Flutter omits `partnerInitial`, `title`, `location`, and cover thumbnail bytes entirely before crossing the platform channel.
- **Countdown Widgets (`CountdownWidgetProvider` & `CountdownCardlessWidgetProvider`):**
  - Both are declared with `android:widgetCategory="home_screen|keyguard"`, dark/light `Intimate Sanctuary` palette (`V-06`), and localized IT/EN strings (`N-07`).
  - **Card variant (`CountdownWidgetProvider`):** Defaults to `4×2` (`targetCellWidth="4"`, `targetCellHeight="2"`) and adapts across `4×2`, `2×2`, `1×4` strip, and `1×2` compact layouts with cover thumbnail or twilight-blush gradient backdrop.
  - **Slim Cardless variant (`CountdownCardlessWidgetProvider`, `docs/design/S3-5b/widget-cardless`):** Defaults to a slimmer `1×4` transparent strip (`targetCellWidth="4"`, `targetCellHeight="1"`, `minHeight="40dp"`) with zero surrounding card frame and adapts across `1×4`, `4×2`, `2×2`, and `1×2` floating Heart-Bridge layouts (`[Tu]/[You] --- ♥ --- [Initial]`). In discreet mode (`S-02`), partner initial, title, and location are hidden (neutral `♥` avatar and generic copy).
  - States: active upcoming (`Xg • Xh` / `Xd • Xh`, `Xh • Xm`, `Xm`), celebratory (`<= 24h` after `targetAtEpochMs`: *"È il momento! ✨"* / *"It's time! ✨"*), empty (no upcoming countdown), unpaired, and discreet (`S-02`).
  - Tapping either widget opens `MainActivity` with route `"home"`. `MainActivity` **never** sets `showWhenLocked="true"`, so tapping a lock-screen widget always requires device unlock.
  - **Local time ticks without network or Flutter spin-up:** `HomeWidgetCoordinator` schedules lightweight native `AlarmManager` (`setAndAllowWhileIdle`, no `SCHEDULE_EXACT_ALARM`) ticks at appropriate intervals (hourly when > 24h away, every 15 minutes or minute-aligned when < 24h away, and at the exact event-reached and +24h boundaries) plus refreshes on `BOOT_COMPLETED`, `TIME_SET`, `TIMEZONE_CHANGED`, and `LOCALE_CHANGED`.

### 2. Privacy Defaults & Unpair Wipe (`S-02`, `S-03`, `AD-06`, `G5-06`)

- **Lock-screen surfaces (`WIDGET_CATEGORY_KEYGUARD` and `FLAG_LOCK` wallpaper):** **Discreet mode ON by default** — displays only the emoji and remaining time (e.g., `✨ 3g • 4h` / `✨ 3d • 4h`), hiding title, location, and cover photo. Showing full countdown details on the lock screen requires an explicit per-device opt-in toggle in Settings.
- **Home screen (`WIDGET_CATEGORY_HOME_SCREEN`):** Displays the full countdown card by default (emoji, title, optional location, live remaining time, and optional downscaled cover thumbnail or twilight-blush gradient), with a local Settings toggle (*"Widget discreti"* / *"Discreet widgets"*) to mask Home screen widgets as well.
- **Cover thumbnail handling:** When a countdown has an E2EE cover photo and non-discreet display is enabled, Flutter downscales the already-decrypted cover image in memory to at most `640×360` JPEG and passes it over `NativeBridge` to app-private `noBackupFilesDir/deep_sky_widgets/countdown_cover.jpg` (excluded from Android Auto Backup via `backup_rules.xml` and `data_extraction_rules.xml`).
- **Complete wipe on unpair/revocation (`S-03`):** `DeepSkyController` calls `NativeBridge.clearWidgetData()`, which atomically clears widget `SharedPreferences`, deletes all files in `deep_sky_widgets/` (thumbnails + lock-screen base photo), resets all `CountdownWidgetProvider` instances to the calm unpaired state, cancels scheduled widget tick alarms, and (if the lock-screen wallpaper composer was active) clears/resets the Deep Sky lock-screen wallpaper (`WallpaperManager.clear(FLAG_LOCK)` or restores clean state).

### 3. Opt-In Lock-Screen Wallpaper Composer (`WallpaperManager.FLAG_LOCK`)

- **Static lock-screen wallpaper only:** Uses `WallpaperManager.setBitmap(bitmap, null, false, WallpaperManager.FLAG_LOCK)` (available since Android 7 / API 24, well within `minSdk = 26`), leaving the user's Home Screen wallpaper untouched, keeping the composed bitmap out of Android's wallpaper backup agent (`allowBackup = false`, `AD-06`, `G5-06`, `R5b-01`), and consuming zero idle battery or RAM.
- **Explicit per-device opt-in (`P-07`, `S-02`):** `android.permission.SET_WALLPAPER` (normal install-time permission) is declared in `AndroidManifest.xml`, but `LockScreenWallpaperCoordinator` **never** modifies the wallpaper unless the user explicitly enables the feature in Settings. A partner can never force lock-screen wallpaper changes on the other device.
- **Composition pipeline (reusable by `S3-6` Drawing):**
  - **Base backdrop:** Either the Deep Sky time-of-day sky gradient (`day` / `twilight` / `night`, default) or a user-chosen base photo selected via the native Android Photo Picker (zero storage permissions, EXIF/GPS stripped per `S-05`, resized to device display dimensions, stored in `noBackupFilesDir/deep_sky_widgets/lock_base.jpg`).
  - **Overlay card & interactive WYSIWYG editor:** Renders the Countdown card (`S-02` discreet mode by default, or full card if opted in) in five selectable shapes (`card`, `cardless`, `pill`, `square`, `circle`) with configurable size (`scalePercent`: `50%..115%`, default `100%`) and full 2D positioning (`horizontalOffsetPercent`: `0%..100%`, default `50%`; `verticalOffsetPercent`: `0%..100%`, default `58%`) over an AA-compliant frosted scrim or drop-shadowed floating cardless typography (`V-07`). The Flutter `LockScreenEditorPage` and `LockScreenPreviewCanvas` mirror `LockScreenLayoutCalculator.kt` strictly proportionally inside the device's physical display aspect ratio (`WindowManager.maximumWindowMetrics` / `getRealMetrics`) for 1:1 WYSIWYG direct-drag positioning plus accessible X/Y fine-tune sliders (`V-07`). The compositor accepts pluggable card renderers so `S3-6` can render a shared drawing card on the same surface.
  - **One-tap Pause / Clear:** Turning off the Settings toggle or tapping *"Clear lock-screen wallpaper"* immediately invokes `WallpaperManager.clear(FLAG_LOCK)` (restoring the system default or letting the user re-apply their own wallpaper) and deletes the stored base photo if requested.

### 4. Push-Triggered Background Refresh (`WorkManager` + Headless Flutter Isolate)

- **Dependency (`SEC-02`, `PD-13`):** Add `androidx.work:work-runtime-ktx` (Apache-2.0, MIT-compatible) to `android/app/build.gradle.kts`.
- **Trigger flow (`ADR-0006`, `ADR-0013`):**
  1. Partner creates/edits a countdown (or sends a drawing in `S3-6`), triggering a data-only FCM wakeup (`l10nKey` = `"wakeup.new_moment"`, etc.).
  2. `DeepSkyFirebaseMessagingService.onMessageReceived` posts the generic lock-screen notification (`S-02`) as before.
  3. If the foreground Flutter engine is attached, `PlatformBridgePlugin.dispatchForegroundWakeup(key)` handles instant sync and widget refresh directly.
  4. If **no** foreground Flutter engine is attached (app closed/killed) **and** at least one Deep Sky widget is placed or the lock-screen wallpaper composer is opted-in, `DeepSkyFirebaseMessagingService` enqueues an expedited `OneTimeWorkRequest` (`ExistingWorkPolicy.REPLACE`, unique name `"deep_sky_widget_bg_sync"`, `NetworkType.CONNECTED` constraint) for `BackgroundWidgetSyncWorker`.
- **Headless Flutter isolate (`deepSkyBackgroundSyncMain`):**
  - `BackgroundWidgetSyncWorker` acquires a process-wide single-flight lock, starts a headless `FlutterEngine` executing `@pragma('vm:entry-point') Future<void> deepSkyBackgroundSyncMain()` with a hard `25s` timeout, waits for completion via a dedicated MethodChannel callback, and destroys the engine immediately in `finally` to reclaim RAM (`ADR-0007`).
  - Inside Dart, `deepSkyBackgroundSyncMain` initializes secure storage, runs a silent E2EE delta sync (`SyncRepository` + `EncryptedBlobService` + `SceneStateMapper` with full `ADR-0012` epoch key support), reconciles `CountdownReminderCoordinator`, pushes the fresh projection to `HomeWidgetCoordinator`, updates `CountdownWidgetProvider`, and (if opted-in) recomposes the `FLAG_LOCK` lock-screen wallpaper.
  - If the foreground engine attaches while the worker is running, the worker yields cleanly without overwriting newer foreground state.

## Alternatives Considered

- **Jetpack Glance (`androidx.glance:glance-appwidget`):** Rejected — introduces Jetpack Compose Gradle plugins and runtime into the Android module solely for two compact widget layouts, increasing build complexity and APK footprint.
- **Live Wallpaper (`WallpaperService`) for pre-Android 16 lock screens:** Rejected — many Android 12–13 OEMs force live wallpapers onto both Home and Lock Screen, and OEM battery managers aggressively kill background live-wallpaper engines.
- **Native Kotlin background sync worker duplicating E2EE crypto:** Rejected — would require re-implementing Ed25519 HTTP auth, XChaCha20-Poly1305 AEAD, HKDF-SHA256, `ADR-0012` epoch rotation, and `SceneStateMapper` in Kotlin, creating high security-drift risk before `G5-09` is evaluated.
- **Foreground-only widget refresh (no `WorkManager`):** Rejected — would leave placed widgets and lock-screen wallpapers stale when the partner creates or edits a countdown (and would still be required for `S3-6` Drawing-on-lock-screen).

## Consequences

- `S3-5b` delivers both Home Screen and Lock Screen Countdown presence across Android 8–16+ (native `keyguard` widgets + opt-in `FLAG_LOCK` composer) with zero backend changes.
- `S3-6` (*Turn-based drawing*) inherits the widget coordinator, `FLAG_LOCK` lock-screen compositor, and push-triggered headless E2EE background sync out of the box.
- Because `BackgroundWidgetSyncWorker` spins up a headless Flutter isolate in the background, `S5b-QA-01` must verify memory cleanup (`FlutterEngine.destroy()`), single-flight locking, and no duplicate/corrupted writes when the user opens the app mid-sync.
- `scripts/check-licenses.py` and non-author review `S5b-SEC-01` must verify the Apache-2.0 `work-runtime-ktx` dependency, `S-02` discreet defaults, `AD-06` backup exclusion, and complete `S-03` unpair/revocation wipe.
