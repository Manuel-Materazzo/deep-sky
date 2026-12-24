import 'dart:convert';

import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';

/// Fixed local time-of-day sky bands computed strictly from device clock (`S-05`, `S2-CTR-02`).
enum SkyPeriod {
  day,
  twilight,
  night;

  /// Resolves the local sky band without GPS or weather APIs (`S-05`).
  ///
  /// - `06:00–17:59` -> [SkyPeriod.day]
  /// - `18:00–20:59` -> [SkyPeriod.twilight]
  /// - `21:00–05:59` -> [SkyPeriod.night]
  static SkyPeriod fromLocalTime(DateTime localTime) {
    final int hour = localTime.hour;
    if (hour >= 6 && hour < 18) {
      return SkyPeriod.day;
    }
    if (hour >= 18 && hour < 21) {
      return SkyPeriod.twilight;
    }
    return SkyPeriod.night;
  }

  String get manifestState => name;

  String localizedLabel(String languageCode) {
    final bool isIt = languageCode == 'it';
    switch (this) {
      case SkyPeriod.day:
        return isIt ? 'Giorno' : 'Day';
      case SkyPeriod.twilight:
        return isIt ? 'Crepuscolo' : 'Twilight';
      case SkyPeriod.night:
        return isIt ? 'Notte' : 'Night';
    }
  }
}

/// Device-local sky / theme preference (`Auto`, `Giorno`, `Notte`, `S2-CTR-02`).
enum SkyTimePreference {
  auto,
  day,
  night;

  String get storageValue => name;

  static SkyTimePreference fromStorage(String? raw) {
    switch (raw) {
      case 'day':
        return SkyTimePreference.day;
      case 'night':
        return SkyTimePreference.night;
      default:
        return SkyTimePreference.auto;
    }
  }

  SkyPeriod resolvePeriod(DateTime localTime) {
    switch (this) {
      case SkyTimePreference.day:
        return SkyPeriod.day;
      case SkyTimePreference.night:
        return SkyPeriod.night;
      case SkyTimePreference.auto:
        return SkyPeriod.fromLocalTime(localTime);
    }
  }

  String localizedLabel(String languageCode) {
    final bool isIt = languageCode == 'it';
    switch (this) {
      case SkyTimePreference.auto:
        return isIt ? 'Automatico (ora locale)' : 'Automatic (local time)';
      case SkyTimePreference.day:
        return isIt ? 'Giorno' : 'Day';
      case SkyTimePreference.night:
        return isIt ? 'Notte' : 'Night';
    }
  }
}

/// Strictly device-local Home view state that NEVER leaves the phone or enters
/// `CoupleRoomSnapshot` / server sync (`P-07`, `S-05`, `S2-CTR-02`).
class LocalSceneViewState {
  const LocalSceneViewState({
    this.lastSeenEventSeq = 0,
    this.lastSeenThoughtEnvelopeId,
    this.skyPreference = SkyTimePreference.auto,
    this.quietHoursEnabled = false,
    this.quietHoursStartMinutes = defaultQuietStartMinutes,
    this.quietHoursEndMinutes = defaultQuietEndMinutes,
    this.languageCode,
    this.dismissedUpdateVersionCode,
    this.discreetHomeWidgets = false,
    this.showFullDetailsOnLockScreen = false,
    this.lockScreenWallpaperEnabled = false,
    this.lockScreenBackdropMode = LockScreenBackdropMode.sky,
    this.lockScreenVerticalOffsetPercent = defaultLockScreenOffsetPercent,
    this.lockScreenHorizontalOffsetPercent =
        defaultLockScreenHorizontalOffsetPercent,
    this.lockScreenCardShape = LockScreenCardShape.card,
    this.lockScreenScalePercent = defaultLockScreenScalePercent,
    this.lockCountdownEnabled = true,
    this.lockDrawingEnabled = false,
    this.lockDrawingShape = LockScreenCardShape.card,
    this.lockDrawingScalePercent = defaultLockScreenScalePercent,
    this.lockDrawingHorizontalOffsetPercent =
        defaultLockScreenHorizontalOffsetPercent,
    this.lockDrawingVerticalOffsetPercent =
        defaultLockDrawingVerticalOffsetPercent,
  });

  static const int defaultQuietStartMinutes = 22 * 60 + 30;
  static const int defaultQuietEndMinutes = 7 * 60 + 30;
  static const int minLockScreenOffsetPercent = 0;
  static const int maxLockScreenOffsetPercent = 100;
  static const int defaultLockScreenOffsetPercent = 58;
  static const int defaultLockScreenHorizontalOffsetPercent = 50;
  static const int defaultLockDrawingVerticalOffsetPercent = 76;
  static const int minLockScreenScalePercent = 50;
  static const int maxLockScreenScalePercent = 115;
  static const int defaultLockScreenScalePercent = 100;

  final int lastSeenEventSeq;
  final String? lastSeenThoughtEnvelopeId;
  final SkyTimePreference skyPreference;
  final bool quietHoursEnabled;
  final int quietHoursStartMinutes;
  final int quietHoursEndMinutes;
  final String? languageCode;
  final int? dismissedUpdateVersionCode;
  final bool discreetHomeWidgets;
  final bool showFullDetailsOnLockScreen;
  final bool lockScreenWallpaperEnabled;
  final LockScreenBackdropMode lockScreenBackdropMode;
  final int lockScreenVerticalOffsetPercent;
  final int lockScreenHorizontalOffsetPercent;
  final LockScreenCardShape lockScreenCardShape;
  final int lockScreenScalePercent;
  final bool lockCountdownEnabled;
  final bool lockDrawingEnabled;
  final LockScreenCardShape lockDrawingShape;
  final int lockDrawingScalePercent;
  final int lockDrawingHorizontalOffsetPercent;
  final int lockDrawingVerticalOffsetPercent;

  /// Evaluates whether [localTime] falls inside the device-local quiet hours window (`S2-D10`).
  bool isQuietHoursActiveAt(DateTime localTime) {
    if (!quietHoursEnabled) {
      return false;
    }
    final int start = quietHoursStartMinutes.clamp(0, 1439);
    final int end = quietHoursEndMinutes.clamp(0, 1439);
    if (start == end) {
      return false;
    }
    final int minutes = localTime.hour * 60 + localTime.minute;
    if (start < end) {
      return minutes >= start && minutes < end;
    }
    return minutes >= start || minutes < end;
  }

  LocalSceneViewState copyWith({
    int? lastSeenEventSeq,
    String? lastSeenThoughtEnvelopeId,
    SkyTimePreference? skyPreference,
    bool? quietHoursEnabled,
    int? quietHoursStartMinutes,
    int? quietHoursEndMinutes,
    String? languageCode,
    int? dismissedUpdateVersionCode,
    bool? discreetHomeWidgets,
    bool? showFullDetailsOnLockScreen,
    bool? lockScreenWallpaperEnabled,
    LockScreenBackdropMode? lockScreenBackdropMode,
    int? lockScreenVerticalOffsetPercent,
    int? lockScreenHorizontalOffsetPercent,
    LockScreenCardShape? lockScreenCardShape,
    int? lockScreenScalePercent,
    bool? lockCountdownEnabled,
    bool? lockDrawingEnabled,
    LockScreenCardShape? lockDrawingShape,
    int? lockDrawingScalePercent,
    int? lockDrawingHorizontalOffsetPercent,
    int? lockDrawingVerticalOffsetPercent,
  }) {
    return LocalSceneViewState(
      lastSeenEventSeq: lastSeenEventSeq ?? this.lastSeenEventSeq,
      lastSeenThoughtEnvelopeId:
          lastSeenThoughtEnvelopeId ?? this.lastSeenThoughtEnvelopeId,
      skyPreference: skyPreference ?? this.skyPreference,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietHoursStartMinutes:
          quietHoursStartMinutes ?? this.quietHoursStartMinutes,
      quietHoursEndMinutes: quietHoursEndMinutes ?? this.quietHoursEndMinutes,
      languageCode: languageCode ?? this.languageCode,
      dismissedUpdateVersionCode:
          dismissedUpdateVersionCode ?? this.dismissedUpdateVersionCode,
      discreetHomeWidgets: discreetHomeWidgets ?? this.discreetHomeWidgets,
      showFullDetailsOnLockScreen:
          showFullDetailsOnLockScreen ?? this.showFullDetailsOnLockScreen,
      lockScreenWallpaperEnabled:
          lockScreenWallpaperEnabled ?? this.lockScreenWallpaperEnabled,
      lockScreenBackdropMode:
          lockScreenBackdropMode ?? this.lockScreenBackdropMode,
      lockScreenVerticalOffsetPercent:
          (lockScreenVerticalOffsetPercent ??
                  this.lockScreenVerticalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
      lockScreenHorizontalOffsetPercent:
          (lockScreenHorizontalOffsetPercent ??
                  this.lockScreenHorizontalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
      lockScreenCardShape: lockScreenCardShape ?? this.lockScreenCardShape,
      lockScreenScalePercent:
          (lockScreenScalePercent ?? this.lockScreenScalePercent).clamp(
            minLockScreenScalePercent,
            maxLockScreenScalePercent,
          ),
      lockCountdownEnabled: lockCountdownEnabled ?? this.lockCountdownEnabled,
      lockDrawingEnabled: lockDrawingEnabled ?? this.lockDrawingEnabled,
      lockDrawingShape: lockDrawingShape ?? this.lockDrawingShape,
      lockDrawingScalePercent:
          (lockDrawingScalePercent ?? this.lockDrawingScalePercent).clamp(
            minLockScreenScalePercent,
            maxLockScreenScalePercent,
          ),
      lockDrawingHorizontalOffsetPercent:
          (lockDrawingHorizontalOffsetPercent ??
                  this.lockDrawingHorizontalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
      lockDrawingVerticalOffsetPercent:
          (lockDrawingVerticalOffsetPercent ??
                  this.lockDrawingVerticalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'lastSeenEventSeq': lastSeenEventSeq,
    'lastSeenThoughtEnvelopeId': lastSeenThoughtEnvelopeId,
    'skyPreference': skyPreference.storageValue,
    'quietHoursEnabled': quietHoursEnabled,
    'quietHoursStartMinutes': quietHoursStartMinutes,
    'quietHoursEndMinutes': quietHoursEndMinutes,
    if (languageCode != null) 'languageCode': languageCode,
    if (dismissedUpdateVersionCode != null)
      'dismissedUpdateVersionCode': dismissedUpdateVersionCode,
    'discreetHomeWidgets': discreetHomeWidgets,
    'showFullDetailsOnLockScreen': showFullDetailsOnLockScreen,
    'lockScreenWallpaperEnabled': lockScreenWallpaperEnabled,
    'lockScreenBackdropMode': lockScreenBackdropMode.storageValue,
    'lockScreenVerticalOffsetPercent': lockScreenVerticalOffsetPercent,
    'lockScreenHorizontalOffsetPercent': lockScreenHorizontalOffsetPercent,
    'lockScreenCardShape': lockScreenCardShape.storageValue,
    'lockScreenScalePercent': lockScreenScalePercent,
    'lockCountdownEnabled': lockCountdownEnabled,
    'lockDrawingEnabled': lockDrawingEnabled,
    'lockDrawingShape': lockDrawingShape.storageValue,
    'lockDrawingScalePercent': lockDrawingScalePercent,
    'lockDrawingHorizontalOffsetPercent': lockDrawingHorizontalOffsetPercent,
    'lockDrawingVerticalOffsetPercent': lockDrawingVerticalOffsetPercent,
  };

  factory LocalSceneViewState.fromJson(Map<String, Object?> json) {
    final String? rawLang = json['languageCode'] as String?;
    final String? normalizedLang = (rawLang == 'it' || rawLang == 'en')
        ? rawLang
        : null;
    return LocalSceneViewState(
      lastSeenEventSeq: json['lastSeenEventSeq'] as int? ?? 0,
      lastSeenThoughtEnvelopeId: json['lastSeenThoughtEnvelopeId'] as String?,
      skyPreference: SkyTimePreference.fromStorage(
        json['skyPreference'] as String?,
      ),
      quietHoursEnabled: json['quietHoursEnabled'] as bool? ?? false,
      quietHoursStartMinutes:
          (json['quietHoursStartMinutes'] as int? ?? defaultQuietStartMinutes)
              .clamp(0, 1439),
      quietHoursEndMinutes:
          (json['quietHoursEndMinutes'] as int? ?? defaultQuietEndMinutes)
              .clamp(0, 1439),
      languageCode: normalizedLang,
      dismissedUpdateVersionCode: json['dismissedUpdateVersionCode'] as int?,
      discreetHomeWidgets: json['discreetHomeWidgets'] as bool? ?? false,
      showFullDetailsOnLockScreen:
          json['showFullDetailsOnLockScreen'] as bool? ?? false,
      lockScreenWallpaperEnabled:
          json['lockScreenWallpaperEnabled'] as bool? ?? false,
      lockScreenBackdropMode: LockScreenBackdropMode.fromStorage(
        json['lockScreenBackdropMode'] as String?,
      ),
      lockScreenVerticalOffsetPercent:
          (json['lockScreenVerticalOffsetPercent'] as int? ??
                  defaultLockScreenOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
      lockScreenHorizontalOffsetPercent:
          (json['lockScreenHorizontalOffsetPercent'] as int? ??
                  defaultLockScreenHorizontalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
      lockScreenCardShape: LockScreenCardShape.fromStorage(
        json['lockScreenCardShape'] as String?,
      ),
      lockScreenScalePercent:
          (json['lockScreenScalePercent'] as int? ??
                  defaultLockScreenScalePercent)
              .clamp(minLockScreenScalePercent, maxLockScreenScalePercent),
      lockCountdownEnabled: json['lockCountdownEnabled'] as bool? ?? true,
      lockDrawingEnabled: json['lockDrawingEnabled'] as bool? ?? false,
      lockDrawingShape: LockScreenCardShape.fromStorage(
        json['lockDrawingShape'] as String?,
      ),
      lockDrawingScalePercent:
          (json['lockDrawingScalePercent'] as int? ??
                  defaultLockScreenScalePercent)
              .clamp(minLockScreenScalePercent, maxLockScreenScalePercent),
      lockDrawingHorizontalOffsetPercent:
          (json['lockDrawingHorizontalOffsetPercent'] as int? ??
                  defaultLockScreenHorizontalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
      lockDrawingVerticalOffsetPercent:
          (json['lockDrawingVerticalOffsetPercent'] as int? ??
                  defaultLockDrawingVerticalOffsetPercent)
              .clamp(minLockScreenOffsetPercent, maxLockScreenOffsetPercent),
    );
  }
}

/// Persists [LocalSceneViewState] exclusively inside device-local [SecureKeyStore] (`P-07`, `S-05`).
class LocalSceneViewStateStore {
  const LocalSceneViewStateStore(this._keyStore);

  static const String storageKey = 'deepsky.local_scene_view_state.v1';

  final SecureKeyStore _keyStore;

  Future<LocalSceneViewState> load() async {
    try {
      final String? raw = await _keyStore.read(storageKey);
      if (raw == null || raw.isEmpty) {
        return const LocalSceneViewState();
      }
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return LocalSceneViewState.fromJson(decoded);
      }
    } catch (_) {}
    return const LocalSceneViewState();
  }

  Future<void> save(LocalSceneViewState state) {
    return _keyStore.write(storageKey, jsonEncode(state.toJson()));
  }

  Future<void> clear() => _keyStore.delete(storageKey);
}
