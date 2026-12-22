import 'dart:math' as math;
import 'dart:typed_data';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:image/image.dart' as img;

/// Backdrop source for the opt-in `FLAG_LOCK` lock-screen wallpaper composer (`ADR-0015`).
enum LockScreenBackdropMode {
  sky,
  photo;

  String get storageValue => name;

  static LockScreenBackdropMode fromStorage(String? raw) {
    return raw == 'photo'
        ? LockScreenBackdropMode.photo
        : LockScreenBackdropMode.sky;
  }
}

/// Visual shape of the Countdown card rendered onto the `FLAG_LOCK` wallpaper (`ADR-0015`).
enum LockScreenCardShape {
  card,
  pill,
  square,
  circle;

  String get storageValue => name;

  static LockScreenCardShape fromStorage(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'pill':
        return LockScreenCardShape.pill;
      case 'square':
        return LockScreenCardShape.square;
      case 'circle':
        return LockScreenCardShape.circle;
      default:
        return LockScreenCardShape.card;
    }
  }
}

/// Native Android widget and lock-screen wallpaper capabilities (`S5b-APP-01`, `ADR-0015`).
class WidgetCapabilities {
  const WidgetCapabilities({
    this.supported = false,
    this.canPinAppWidget = false,
    this.activeWidgetCount = 0,
    this.supportsLockScreenWidgets = false,
    this.supportsLockScreenWallpaper = false,
    this.lockScreenWallpaperEnabled = false,
    this.backdropMode = LockScreenBackdropMode.sky,
    this.verticalOffsetPercent = 58,
    this.horizontalOffsetPercent = 50,
    this.cardShape = LockScreenCardShape.card,
    this.scalePercent = 100,
    this.canvasWidth = 1080,
    this.canvasHeight = 2400,
    this.hasLockScreenBasePhoto = false,
  });

  final bool supported;
  final bool canPinAppWidget;
  final int activeWidgetCount;
  final bool supportsLockScreenWidgets;
  final bool supportsLockScreenWallpaper;
  final bool lockScreenWallpaperEnabled;
  final LockScreenBackdropMode backdropMode;
  final int verticalOffsetPercent;
  final int horizontalOffsetPercent;
  final LockScreenCardShape cardShape;
  final int scalePercent;
  final int canvasWidth;
  final int canvasHeight;
  final bool hasLockScreenBasePhoto;

  /// Portrait aspect ratio matching Android's rendered `FLAG_LOCK` canvas.
  double get canvasAspectRatio {
    final int safeW = canvasWidth > 0 ? canvasWidth : 1080;
    final int safeH = canvasHeight > 0 ? canvasHeight : 2400;
    return (safeW / safeH).clamp(0.35, 0.75);
  }

  factory WidgetCapabilities.fromMap(Map<Object?, Object?> map) {
    return WidgetCapabilities(
      supported: map['supported'] as bool? ?? false,
      canPinAppWidget: map['canPinAppWidget'] as bool? ?? false,
      activeWidgetCount: (map['activeWidgetCount'] as num?)?.toInt() ?? 0,
      supportsLockScreenWidgets:
          map['supportsLockScreenWidgets'] as bool? ?? false,
      supportsLockScreenWallpaper:
          map['supportsLockScreenWallpaper'] as bool? ?? false,
      lockScreenWallpaperEnabled:
          map['lockScreenWallpaperEnabled'] as bool? ?? false,
      backdropMode: LockScreenBackdropMode.fromStorage(
        map['backdropMode'] as String?,
      ),
      verticalOffsetPercent:
          (map['verticalOffsetPercent'] as num?)?.toInt() ?? 58,
      horizontalOffsetPercent:
          (map['horizontalOffsetPercent'] as num?)?.toInt() ?? 50,
      cardShape: LockScreenCardShape.fromStorage(map['cardShape'] as String?),
      scalePercent: (map['scalePercent'] as num?)?.toInt() ?? 100,
      canvasWidth: (map['canvasWidth'] as num?)?.toInt() ?? 1080,
      canvasHeight: (map['canvasHeight'] as num?)?.toInt() ?? 2400,
      hasLockScreenBasePhoto: map['hasLockScreenBasePhoto'] as bool? ?? false,
    );
  }
}

/// Countdown slot projection stored on-device for Android `RemoteViews` and
/// lock-screen composition (`ADR-0015`, `S-01`, `S-02`).
///
/// Strictly forbids carrying todos, notes, recovery keys, or session tokens.
class CountdownWidgetSlot {
  const CountdownWidgetSlot({
    required this.countdownId,
    required this.emoji,
    required this.targetAtEpochMs,
    this.title,
    this.location,
    this.hasCoverThumbnail = false,
  });

  final String countdownId;
  final String emoji;
  final String? title;
  final String? location;
  final int targetAtEpochMs;
  final bool hasCoverThumbnail;

  Map<String, Object?> toJson() => <String, Object?>{
    'countdownId': countdownId,
    'emoji': emoji,
    if (title != null && title!.isNotEmpty) 'title': title,
    if (location != null && location!.isNotEmpty) 'location': location,
    'targetAtEpochMs': targetAtEpochMs,
    'hasCoverThumbnail': hasCoverThumbnail,
  };
}

/// Versioned (`schemaVersion = 1`) widget projection payload (`ADR-0015`).
class WidgetProjection {
  const WidgetProjection({
    this.schemaVersion = currentSchemaVersion,
    required this.paired,
    required this.languageCode,
    required this.themeMode,
    required this.skyPeriod,
    required this.discreetHomeWidgets,
    required this.showFullDetailsOnLockScreen,
    required this.updatedAtEpochMs,
    this.countdown,
  });

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final bool paired;
  final String languageCode;
  final String themeMode;
  final String skyPeriod;
  final bool discreetHomeWidgets;
  final bool showFullDetailsOnLockScreen;
  final int updatedAtEpochMs;
  final CountdownWidgetSlot? countdown;

  bool get isDiscreetOnly =>
      discreetHomeWidgets && !showFullDetailsOnLockScreen;

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'paired': paired,
    'languageCode': languageCode,
    'themeMode': themeMode,
    'skyPeriod': skyPeriod,
    'discreetHomeWidgets': discreetHomeWidgets,
    'showFullDetailsOnLockScreen': showFullDetailsOnLockScreen,
    'updatedAtEpochMs': updatedAtEpochMs,
    'slots': <String, Object?>{
      if (paired && countdown != null) 'countdown': countdown!.toJson(),
    },
  };

  /// Stable signature used to avoid redundant platform channel updates.
  String signature() =>
      '$schemaVersion|$paired|$languageCode|$themeMode|$skyPeriod|'
      '$discreetHomeWidgets|$showFullDetailsOnLockScreen|'
      '${countdown?.countdownId}|${countdown?.emoji}|${countdown?.title}|'
      '${countdown?.location}|${countdown?.targetAtEpochMs}|'
      '${countdown?.hasCoverThumbnail}';
}

/// Pure-Dart mapper projecting decrypted Countdown state into [WidgetProjection]
/// while enforcing `S-01` minimal-data and `S-02` privacy redaction (`S5b-APP-01`).
class WidgetProjectionMapper {
  WidgetProjectionMapper._();

  static const int maxThumbnailWidth = 640;
  static const int maxThumbnailHeight = 360;
  static const int thumbnailJpegQuality = 82;

  static bool isDiscreetOnly({
    required bool discreetHomeWidgets,
    required bool showFullDetailsOnLockScreen,
  }) => discreetHomeWidgets && !showFullDetailsOnLockScreen;

  static WidgetProjection build({
    required bool paired,
    required SharedCountdown? homeCountdown,
    required String languageCode,
    required bool isNight,
    required SkyPeriod skyPeriod,
    required bool discreetHomeWidgets,
    required bool showFullDetailsOnLockScreen,
    required DateTime nowUtc,
  }) {
    final String cleanLang = languageCode == 'en' ? 'en' : 'it';
    final String cleanTheme = isNight ? 'dark' : 'light';
    final DateTime resolvedNow = nowUtc.toUtc();
    final bool discreetOnly = isDiscreetOnly(
      discreetHomeWidgets: discreetHomeWidgets,
      showFullDetailsOnLockScreen: showFullDetailsOnLockScreen,
    );

    CountdownWidgetSlot? slot;
    if (paired && homeCountdown != null && !homeCountdown.isPast(resolvedNow)) {
      slot = CountdownWidgetSlot(
        countdownId: homeCountdown.countdownId,
        emoji: discreetOnly
            ? SharedCountdown.defaultEmoji
            : homeCountdown.emoji,
        title: discreetOnly ? null : homeCountdown.title,
        location: discreetOnly ? null : homeCountdown.location,
        targetAtEpochMs: homeCountdown.targetAtUtc
            .toUtc()
            .millisecondsSinceEpoch,
        hasCoverThumbnail: !discreetOnly && homeCountdown.coverBlob != null,
      );
    }

    return WidgetProjection(
      paired: paired,
      languageCode: cleanLang,
      themeMode: cleanTheme,
      skyPeriod: skyPeriod.manifestState,
      discreetHomeWidgets: discreetHomeWidgets,
      showFullDetailsOnLockScreen: showFullDetailsOnLockScreen,
      updatedAtEpochMs: resolvedNow.millisecondsSinceEpoch,
      countdown: slot,
    );
  }

  /// Downscales already-decrypted cover photo bytes in memory to at most `640×360`
  /// clean JPEG (`ADR-0007`, `ADR-0015`, `S-05`) before crossing the platform channel.
  static Uint8List? downscaleCoverThumbnail(Uint8List? rawBytes) {
    if (rawBytes == null || rawBytes.isEmpty) {
      return null;
    }
    final img.Image? decoded = img.decodeImage(rawBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return null;
    }
    final img.Image resized;
    if (decoded.width <= maxThumbnailWidth &&
        decoded.height <= maxThumbnailHeight) {
      resized = decoded;
    } else {
      final double ratio = math.min(
        maxThumbnailWidth / decoded.width,
        maxThumbnailHeight / decoded.height,
      );
      resized = img.copyResize(
        decoded,
        width: math.max(1, (decoded.width * ratio).round()),
        height: math.max(1, (decoded.height * ratio).round()),
        interpolation: img.Interpolation.linear,
      );
    }
    resized.exif.clear();
    return Uint8List.fromList(
      img.encodeJpg(resized, quality: thumbnailJpegQuality),
    );
  }
}
