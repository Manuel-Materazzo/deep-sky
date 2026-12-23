import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:flutter/services.dart';

/// Bridge to Android native capabilities (installer, widgets, runtime FCM)
/// over a single structured MethodChannel (APP-02, TC-01).
class NativeBridge {
  const NativeBridge([this._channel = const MethodChannel(channelName)]);

  static const String channelName = 'com.vectevo.deep_sky/platform';
  static final Map<MethodChannel, void Function(String uri)>
  _deepLinkListeners = <MethodChannel, void Function(String uri)>{};
  static final Map<MethodChannel, void Function(String l10nKey)>
  _pushWakeupListeners = <MethodChannel, void Function(String l10nKey)>{};
  static final Map<MethodChannel, void Function(String route)>
  _notificationTapListeners = <MethodChannel, void Function(String route)>{};

  final MethodChannel _channel;

  /// Verifies the Flutter <-> Kotlin channel responds as expected.
  Future<String> ping() async {
    final String? reply = await _channel.invokeMethod<String>('ping');
    if (reply == null) {
      throw PlatformException(
        code: 'null_reply',
        message: 'Native platform channel returned null for ping.',
      );
    }
    return reply;
  }

  /// Queries Android runtime metadata and install-permission support.
  Future<PlatformCapabilities> getPlatformCapabilities() async {
    final Map<Object?, Object?>? result = await _channel
        .invokeMethod<Map<Object?, Object?>>('getPlatformCapabilities');
    if (result == null) {
      throw PlatformException(
        code: 'null_reply',
        message: 'Native platform channel returned null for getPlatformCapabilities.',
      );
    }
    return PlatformCapabilities.fromMap(result);
  }

  /// Checks whether Android allows this app to launch the APK package installer.
  Future<bool> canRequestPackageInstalls() async {
    final bool? granted = await _channel.invokeMethod<bool>(
      'canRequestPackageInstalls',
    );
    return granted ?? false;
  }

  /// Opens the Android system settings screen to allow APK installs from this app.
  Future<void> openInstallPermissionSettings() async {
    await _channel.invokeMethod<void>('openInstallPermissionSettings');
  }

  /// Returns app-private staging directory and available storage bytes for APK downloads.
  Future<UpdateStorageInfo> getUpdateStorageInfo() async {
    final Map<Object?, Object?>? result = await _channel
        .invokeMethod<Map<Object?, Object?>>('getUpdateStorageInfo');
    if (result == null) {
      throw PlatformException(
        code: 'null_reply',
        message:
            'Native platform channel returned null for getUpdateStorageInfo.',
      );
    }
    return UpdateStorageInfo.fromMap(result);
  }

  /// Verifies and commits an Android PackageInstaller session for [apkPath].
  Future<String> installVerifiedApk(String apkPath) async {
    final String? status = await _channel.invokeMethod<String>(
      'installVerifiedApk',
      <String, String>{'apkPath': apkPath},
    );
    if (status == null) {
      throw PlatformException(
        code: 'null_reply',
        message:
            'Native platform channel returned null for installVerifiedApk.',
      );
    }
    return status;
  }

  /// Initializes Android FirebaseApp at runtime and returns the active FCM token (SP-01).
  Future<String> configureRuntimePush(RuntimeFirebaseConfig config) async {
    final String? token = await _channel
        .invokeMethod<String>('configureRuntimePush', config.toChannelArgs())
        .timeout(const Duration(seconds: 20));
    if (token == null || token.isEmpty) {
      throw PlatformException(
        code: 'null_reply',
        message: 'Native platform channel returned null/empty FCM registration token.',
      );
    }
    return token;
  }

  /// Reads persisted runtime Firebase state and local wakeup diagnostics (SP-01).
  Future<NativePushStatus> getPushStatus() async {
    final Map<Object?, Object?>? result = await _channel
        .invokeMethod<Map<Object?, Object?>>('getPushStatus');
    if (result == null) {
      throw PlatformException(
        code: 'null_reply',
        message: 'Native platform channel returned null for getPushStatus.',
      );
    }
    return NativePushStatus.fromMap(result);
  }

  /// Returns and clears any rotated FCM token captured by FirebaseMessagingService.onNewToken.
  Future<String?> consumePendingPushToken() async {
    final String? token = await _channel.invokeMethod<String>(
      'consumePendingPushToken',
    );
    if (token == null || token.isEmpty) {
      return null;
    }
    return token;
  }

  /// Clears stored runtime Firebase configuration from native preferences.
  Future<void> clearRuntimePushConfig() async {
    await _channel.invokeMethod<void>('clearRuntimePushConfig');
  }

  /// Requests Android 13+ POST_NOTIFICATIONS runtime permission when needed.
  Future<bool> requestNotificationPermission() async {
    final bool? granted = await _channel
        .invokeMethod<bool>('requestNotificationPermission')
        .timeout(const Duration(seconds: 25));
    return granted ?? false;
  }

  /// Opens the Android system notification settings screen for Deep Sky.
  Future<bool> openNotificationSettings() async {
    try {
      final bool? opened = await _channel.invokeMethod<bool>(
        'openNotificationSettings',
      );
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the native Android share sheet with [text] and optional [subject].
  ///
  /// Returns `false` when unavailable (e.g. headless tests or desktop hosts).
  Future<bool> shareText({required String text, String? subject}) async {
    try {
      final bool? launched = await _channel.invokeMethod<bool>(
        'shareText',
        <String, Object?>{
          'text': text,
          if (subject != null && subject.isNotEmpty) 'subject': subject,
        },
      );
      return launched ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the native CameraX QR code scanner (`S1-D06`, `S1-D10`) and returns
  /// the decoded text, or `null` if cancelled or unsupported on this platform.
  ///
  /// Propagates [PlatformException] for explicit camera permission denials or
  /// hardware failures so the UI can display a calm localized hint.
  Future<String?> scanQrCode({
    String? title,
    String? hint,
    String? cancelLabel,
  }) async {
    try {
      final String? payload = await _channel.invokeMethod<String>(
        'scanQrCode',
        <String, Object?>{
          if (title != null && title.isNotEmpty) 'title': title,
          if (hint != null && hint.isNotEmpty) 'hint': hint,
          if (cancelLabel != null && cancelLabel.isNotEmpty)
            'cancelLabel': cancelLabel,
        },
      );
      if (payload == null || payload.trim().isEmpty) {
        return null;
      }
      return payload.trim();
    } on MissingPluginException {
      return null;
    }
  }

  /// Registers a listener for deep-link invite URIs arriving while the app is open (`S1-APP-01`).
  void setDeepLinkListener(void Function(String uri)? listener) {
    if (listener == null) {
      _deepLinkListeners.remove(_channel);
    } else {
      _deepLinkListeners[_channel] = listener;
    }
    _syncChannelHandler();
  }

  /// Registers a listener for foreground FCM wakeups forwarded from native Android (`AU-18`).
  void setPushWakeupListener(void Function(String l10nKey)? listener) {
    if (listener == null) {
      _pushWakeupListeners.remove(_channel);
    } else {
      _pushWakeupListeners[_channel] = listener;
    }
    _syncChannelHandler();
  }

  /// Registers a listener for notification taps forwarded from native Android (`S3-AND-01`).
  void setNotificationTapListener(void Function(String route)? listener) {
    if (listener == null) {
      _notificationTapListeners.remove(_channel);
    } else {
      _notificationTapListeners[_channel] = listener;
    }
    _syncChannelHandler();
  }

  void _syncChannelHandler() {
    final bool hasDeepLink = _deepLinkListeners.containsKey(_channel);
    final bool hasWakeup = _pushWakeupListeners.containsKey(_channel);
    final bool hasNotifTap = _notificationTapListeners.containsKey(_channel);
    if (!hasDeepLink && !hasWakeup && !hasNotifTap) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onDeepLink') {
        final String? uri = call.arguments as String?;
        final void Function(String)? cb = _deepLinkListeners[_channel];
        if (cb != null && uri != null && uri.trim().isNotEmpty) {
          cb(uri.trim());
        }
      } else if (call.method == 'onPushWakeup') {
        final String? key = call.arguments as String?;
        final void Function(String)? cb = _pushWakeupListeners[_channel];
        if (cb != null && key != null && key.trim().isNotEmpty) {
          cb(key.trim());
        }
      } else if (call.method == 'onNotificationTap') {
        final String? route = call.arguments as String?;
        final void Function(String)? cb = _notificationTapListeners[_channel];
        if (cb != null && route != null && route.trim().isNotEmpty) {
          cb(route.trim());
        }
      }
    });
  }

  /// Reads and clears any pending notification route captured at app launch (`S3-AND-01`).
  Future<String?> consumePendingNotificationRoute() async {
    try {
      final String? route = await _channel.invokeMethod<String>(
        'consumePendingNotificationRoute',
      );
      if (route == null || route.trim().isEmpty) {
        return null;
      }
      return route.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Mirrors device-local quiet hours into Android `SharedPreferences` (`S3-AND-01`, `P-07`).
  Future<void> setQuietHours({
    required bool enabled,
    required int startMinutes,
    required int endMinutes,
  }) async {
    try {
      await _channel.invokeMethod<void>('setQuietHours', <String, Object?>{
        'enabled': enabled,
        'startMinutes': startMinutes,
        'endMinutes': endMinutes,
      });
    } on MissingPluginException {
      // Desktop / headless tests run without Android platform channels.
    } on PlatformException {
      // Best-effort local sync.
    }
  }

  /// Reads device-local quiet hours from Android `SharedPreferences` (`S3-AND-01`).
  Future<({bool enabled, int startMinutes, int endMinutes})?>
  getQuietHours() async {
    try {
      final Map<Object?, Object?>? result = await _channel
          .invokeMethod<Map<Object?, Object?>>('getQuietHours');
      if (result == null) {
        return null;
      }
      return (
        enabled: result['enabled'] as bool? ?? false,
        startMinutes: result['startMinutes'] as int? ?? 1350,
        endMinutes: result['endMinutes'] as int? ?? 450,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Mirrors the active in-app language (`"it"` | `"en"`) to Android `SharedPreferences` (`N-07`).
  Future<void> setNotificationLanguage(String languageCode) async {
    try {
      await _channel.invokeMethod<void>(
        'setNotificationLanguage',
        <String, Object?>{'languageCode': languageCode},
      );
    } on MissingPluginException {
      // Desktop / headless tests run without Android platform channels.
    } on PlatformException {
      // Best-effort local sync.
    }
  }

  /// Reads and clears any pending deep-link invite URI captured at app launch (`S1-APP-01`).
  Future<String?> consumePendingDeepLink() async {
    try {
      final String? uri = await _channel.invokeMethod<String>(
        'consumePendingDeepLink',
      );
      if (uri == null || uri.trim().isEmpty) {
        return null;
      }
      return uri.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Enables or disables `FLAG_SECURE` on the host Android window (`CA-10`).
  Future<void> setSecureScreen(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setSecureScreen', <String, Object?>{
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Desktop / headless widget tests run without Android platform channels.
    } on PlatformException {
      // Best-effort window protection.
    }
  }

  /// Copies [text] marked as sensitive (`EXTRA_IS_SENSITIVE`) and clears it
  /// from the Android clipboard after [clearAfterSeconds] (`CA-10`).
  Future<void> copySensitiveText(
    String text, {
    int clearAfterSeconds = 45,
  }) async {
    try {
      final bool? handled = await _channel.invokeMethod<bool>(
        'copySensitiveText',
        <String, Object?>{'text': text, 'clearAfterSeconds': clearAfterSeconds},
      );
      if (handled == true) {
        return;
      }
    } on MissingPluginException {
      // Fall back to standard Clipboard in headless tests / non-Android hosts.
    } on PlatformException {
      // Fall back to standard Clipboard if native helper fails.
    }
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// Returns `true` when the active Android network is unmetered (e.g. Wi-Fi) (`S2-APP-02`).
  ///
  /// Defaults to `true` on desktop/headless hosts without Android platform channels.
  Future<bool> isConnectionUnmetered() async {
    try {
      final bool? unmetered = await _channel.invokeMethod<bool>(
        'isConnectionUnmetered',
      );
      return unmetered ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// Returns the app-private directory used for verified content packs (`S2-APP-02`, `AD-06`).
  Future<String?> getContentPackRootDir() async {
    try {
      final String? path = await _channel.invokeMethod<String>(
        'getContentPackRootDir',
      );
      if (path == null || path.trim().isEmpty) {
        return null;
      }
      return path.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Returns the app-private directory used for the encrypted offline event cache (`AU-05`).
  Future<String?> getOfflineCacheRootDir() async {
    try {
      final String? path = await _channel.invokeMethod<String>(
        'getOfflineCacheRootDir',
      );
      if (path == null || path.trim().isEmpty) {
        return null;
      }
      return path.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Returns the app-private cache directory for decrypted E2EE blobs (`AD-06`, `G5-06`, `ADR-0014`).
  Future<String?> getBlobCacheRootDir() async {
    try {
      final String? path = await _channel.invokeMethod<String>(
        'getBlobCacheRootDir',
      );
      if (path == null || path.trim().isEmpty) {
        return null;
      }
      return path.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Launches the native Android Photo Picker / desktop file picker and returns
  /// an EXIF-stripped 16:9 JPEG byte buffer, or `null` if cancelled (`S5-AND-01`, `S-05`).
  Future<Uint8List?> pickCountdownCoverPhoto() async {
    try {
      final Uint8List? bytes = await _channel.invokeMethod<Uint8List>(
        'pickCountdownCoverPhoto',
      );
      if (bytes == null || bytes.isEmpty) {
        return null;
      }
      return bytes;
    } on MissingPluginException {
      return null;
    }
  }

  /// Reconciles strictly on-device Countdown reminders (`S5-AND-01`, `S-01`, `S-02`).
  Future<void> syncCountdownReminders(
    List<CountdownReminderSpec> reminders,
  ) async {
    try {
      await _channel.invokeMethod<void>(
        'syncCountdownReminders',
        <String, Object?>{
          'reminders': reminders
              .map((CountdownReminderSpec r) => r.toChannelMap())
              .toList(growable: false),
        },
      );
    } on MissingPluginException {
      // Headless tests or desktop platforms without alarm scheduling.
    } on PlatformException {
      // Best-effort local reminder reconciliation.
    }
  }

  /// Cancels all scheduled Countdown reminders (called on unpair / revocation, `S-03`).
  Future<void> clearCountdownReminders() async {
    try {
      await _channel.invokeMethod<void>('clearCountdownReminders');
    } on MissingPluginException {
      // Headless tests / non-Android hosts.
    } on PlatformException {
      // Best-effort cleanup.
    }
  }

  /// Displays a discreet local notification on desktop hosts (Windows, `S5-APP-02`, `S-02`).
  Future<bool> showLocalNotification({
    required String title,
    required String body,
  }) async {
    try {
      final bool? shown = await _channel.invokeMethod<bool>(
        'showLocalNotification',
        <String, Object?>{'title': title, 'body': body},
      );
      return shown ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Launches the native Android Photo Picker / desktop file picker for a
  /// square EXIF-stripped PNG photo sticker for turn-based drawing (`S6-AND-01`, `S-05`).
  Future<Uint8List?> pickDrawingPhotoSticker() async {
    try {
      final Uint8List? bytes = await _channel.invokeMethod<Uint8List>(
        'pickDrawingPhotoSticker',
      );
      if (bytes == null || bytes.isEmpty) {
        return null;
      }
      return bytes;
    } on MissingPluginException {
      return null;
    }
  }

  /// Persists [projection] + optional downscaled cover thumbnail / drawing preview
  /// to Android widget storage and refreshes placed widgets & opted-in `FLAG_LOCK`.
  Future<bool> syncWidgetSnapshot(
    WidgetProjection projection, {
    Uint8List? coverThumbnailBytes,
    Uint8List? drawingPreviewBytes,
    bool fromBackground = false,
  }) async {
    try {
      final bool? applied = await _channel.invokeMethod<bool>(
        'syncWidgetSnapshot',
        <String, Object?>{
          'projection': projection.toJson(),
          if (coverThumbnailBytes != null && coverThumbnailBytes.isNotEmpty)
            'coverThumbnailBytes': coverThumbnailBytes,
          if (drawingPreviewBytes != null && drawingPreviewBytes.isNotEmpty)
            'drawingPreviewBytes': drawingPreviewBytes,
          'fromBackground': fromBackground,
        },
      );
      return applied ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Clears all widget projections, thumbnails, base photos, tick alarms, and
  /// Deep Sky `FLAG_LOCK` wallpaper (`S-03`, `AD-06`, `ADR-0015`).
  Future<void> clearWidgetData() async {
    try {
      await _channel.invokeMethod<void>('clearWidgetData');
    } on MissingPluginException {
      // Headless tests / non-Android hosts.
    } on PlatformException {
      // Best-effort cleanup.
    }
  }

  /// Requests the Android launcher to pin the Countdown widget (`API 26+`, `ADR-0015`).
  Future<bool> requestPinCountdownWidget({
    CountdownWidgetVariant variant = CountdownWidgetVariant.card,
  }) async {
    try {
      final bool? accepted = await _channel.invokeMethod<bool>(
        'requestPinCountdownWidget',
        <String, Object?>{'variant': variant.storageValue},
      );
      return accepted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Requests the Android launcher to pin the Drawing widget (`API 26+`, `ADR-0016`).
  Future<bool> requestPinDrawingWidget({
    CountdownWidgetVariant variant = CountdownWidgetVariant.card,
  }) async {
    try {
      final bool? accepted = await _channel.invokeMethod<bool>(
        'requestPinDrawingWidget',
        <String, Object?>{'variant': variant.storageValue},
      );
      return accepted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Queries native Android widget & lock-screen wallpaper capabilities (`S5b-APP-01`).
  Future<WidgetCapabilities> getWidgetCapabilities() async {
    try {
      final Map<Object?, Object?>? result = await _channel
          .invokeMethod<Map<Object?, Object?>>('getWidgetCapabilities');
      if (result == null) {
        return const WidgetCapabilities();
      }
      return WidgetCapabilities.fromMap(result);
    } on MissingPluginException {
      return const WidgetCapabilities();
    } on PlatformException {
      return const WidgetCapabilities();
    }
  }

  /// Launches the native Android Photo Picker for an EXIF-stripped lock-screen base photo
  /// and returns a lightweight preview JPEG buffer (`S5b-AND-01`, `S-05`).
  Future<Uint8List?> pickLockScreenBasePhoto() async {
    try {
      final Uint8List? preview = await _channel.invokeMethod<Uint8List>(
        'pickLockScreenBasePhoto',
      );
      if (preview == null || preview.isEmpty) {
        return null;
      }
      return preview;
    } on MissingPluginException {
      return null;
    }
  }

  /// Loads a lightweight preview of the stored EXIF-stripped lock-screen base photo, if any.
  Future<Uint8List?> loadLockScreenBasePhotoPreview() async {
    try {
      final Uint8List? preview = await _channel.invokeMethod<Uint8List>(
        'loadLockScreenBasePhotoPreview',
      );
      if (preview == null || preview.isEmpty) {
        return null;
      }
      return preview;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Persists opt-in `FLAG_LOCK` wallpaper settings and recomposes/clears the lock screen (`ADR-0015`).
  Future<bool> applyLockScreenWallpaper({
    required bool enabled,
    required LockScreenBackdropMode backdropMode,
    required int verticalOffsetPercent,
    int horizontalOffsetPercent = 50,
    LockScreenCardShape cardShape = LockScreenCardShape.card,
    int scalePercent = 100,
    bool? countdownEnabled,
    bool? drawingEnabled,
    LockScreenCardShape? drawingShape,
    int? drawingScalePercent,
    int? drawingHorizontalOffsetPercent,
    int? drawingVerticalOffsetPercent,
  }) async {
    try {
      final bool? applied = await _channel.invokeMethod<bool>(
        'applyLockScreenWallpaper',
        <String, Object?>{
          'enabled': enabled,
          'backdropMode': backdropMode.storageValue,
          'verticalOffsetPercent': verticalOffsetPercent,
          'horizontalOffsetPercent': horizontalOffsetPercent,
          'cardShape': cardShape.storageValue,
          'scalePercent': scalePercent,
          'countdownEnabled': ?countdownEnabled,
          'drawingEnabled': ?drawingEnabled,
          if (drawingShape != null) 'drawingShape': drawingShape.storageValue,
          'drawingScalePercent': ?drawingScalePercent,
          'drawingHorizontalOffsetPercent': ?drawingHorizontalOffsetPercent,
          'drawingVerticalOffsetPercent': ?drawingVerticalOffsetPercent,
        },
      );
      return applied ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Immediately clears the Deep Sky `FLAG_LOCK` lock-screen wallpaper (`ADR-0015`).
  Future<bool> clearLockScreenWallpaper({bool deleteBasePhoto = false}) async {
    try {
      final bool? cleared = await _channel.invokeMethod<bool>(
        'clearLockScreenWallpaper',
        <String, Object?>{'deleteBasePhoto': deleteBasePhoto},
      );
      return cleared ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
