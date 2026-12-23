import 'dart:math' as math;
import 'dart:typed_data';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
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
  cardless,
  pill,
  square,
  circle;

  String get storageValue => name;

  static LockScreenCardShape fromStorage(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'cardless':
        return LockScreenCardShape.cardless;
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

/// Android Home/Lock AppWidget style variant (`S5b-D01`, `ADR-0015`).
enum CountdownWidgetVariant {
  card,
  cardless;

  String get storageValue => name;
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
    this.lockCountdownEnabled = true,
    this.lockDrawingEnabled = false,
    this.drawingShape = LockScreenCardShape.card,
    this.drawingScalePercent = 100,
    this.drawingHorizontalOffsetPercent = 50,
    this.drawingVerticalOffsetPercent = 76,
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
  final bool lockCountdownEnabled;
  final bool lockDrawingEnabled;
  final LockScreenCardShape drawingShape;
  final int drawingScalePercent;
  final int drawingHorizontalOffsetPercent;
  final int drawingVerticalOffsetPercent;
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
      lockCountdownEnabled: map['lockCountdownEnabled'] as bool? ?? true,
      lockDrawingEnabled: map['lockDrawingEnabled'] as bool? ?? false,
      drawingShape: LockScreenCardShape.fromStorage(
        map['drawingShape'] as String?,
      ),
      drawingScalePercent: (map['drawingScalePercent'] as num?)?.toInt() ?? 100,
      drawingHorizontalOffsetPercent:
          (map['drawingHorizontalOffsetPercent'] as num?)?.toInt() ?? 50,
      drawingVerticalOffsetPercent:
          (map['drawingVerticalOffsetPercent'] as num?)?.toInt() ?? 76,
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

/// Additive Drawing slot projection stored on-device for Android `RemoteViews`
/// and `FLAG_LOCK` multi-widget composition (`ADR-0016`, `S-01`, `S-02`).
class DrawingWidgetSlot {
  const DrawingWidgetSlot({
    required this.drawingId,
    required this.isMyTurn,
    required this.turnCount,
    required this.updatedAtEpochMs,
    this.hasPreviewImage = false,
    this.title,
    this.latestNote,
    this.authorInitial,
  });

  final String drawingId;
  final bool isMyTurn;
  final int turnCount;
  final int updatedAtEpochMs;
  final bool hasPreviewImage;
  final String? title;
  final String? latestNote;
  final String? authorInitial;

  Map<String, Object?> toJson() => <String, Object?>{
    'drawingId': drawingId,
    'isMyTurn': isMyTurn,
    'turnCount': turnCount,
    'updatedAtEpochMs': updatedAtEpochMs,
    'hasPreviewImage': hasPreviewImage,
    if (title != null && title!.isNotEmpty) 'title': title,
    if (latestNote != null && latestNote!.isNotEmpty) 'latestNote': latestNote,
    if (authorInitial != null && authorInitial!.isNotEmpty)
      'authorInitial': authorInitial,
  };
}

/// Versioned (`schemaVersion = 1`) widget projection payload (`ADR-0015`, `ADR-0016`).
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
    this.partnerInitial,
    this.countdown,
    this.drawing,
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
  final String? partnerInitial;
  final CountdownWidgetSlot? countdown;
  final DrawingWidgetSlot? drawing;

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
    if (paired &&
        !isDiscreetOnly &&
        partnerInitial != null &&
        partnerInitial!.isNotEmpty)
      'partnerInitial': partnerInitial,
    'slots': <String, Object?>{
      if (paired && countdown != null) 'countdown': countdown!.toJson(),
      if (paired && drawing != null) 'drawing': drawing!.toJson(),
    },
  };

  /// Stable signature used to avoid redundant platform channel updates.
  String signature() =>
      '$schemaVersion|$paired|$languageCode|$themeMode|$skyPeriod|'
      '$discreetHomeWidgets|$showFullDetailsOnLockScreen|'
      '${isDiscreetOnly ? "" : (partnerInitial ?? "")}|'
      '${countdown?.countdownId}|${countdown?.emoji}|${countdown?.title}|'
      '${countdown?.location}|${countdown?.targetAtEpochMs}|'
      '${countdown?.hasCoverThumbnail}|'
      '${drawing?.drawingId}|${drawing?.isMyTurn}|${drawing?.turnCount}|'
      '${drawing?.updatedAtEpochMs}|${drawing?.title}|${drawing?.latestNote}|'
      '${drawing?.hasPreviewImage}';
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

  /// Extracts a single uppercase initial character for the cardless heart-bridge
  /// widget (`S5b-D01`, `S-01`), ignoring generic placeholder device labels.
  static String? extractPartnerInitial(String? rawLabel) {
    final String trimmed = rawLabel?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    final String lower = trimmed.toLowerCase();
    if (lower == 'telefono principale' ||
        lower == 'primary phone' ||
        lower == 'android device') {
      return null;
    }
    final int firstRune = trimmed.runes.first;
    final String firstChar = String.fromCharCode(firstRune).trim();
    if (firstChar.isEmpty) {
      return null;
    }
    return firstChar.toUpperCase();
  }

  static WidgetProjection build({
    required bool paired,
    required SharedCountdown? homeCountdown,
    SharedDrawing? latestActiveDrawing,
    required String languageCode,
    required bool isNight,
    required SkyPeriod skyPeriod,
    required bool discreetHomeWidgets,
    required bool showFullDetailsOnLockScreen,
    required DateTime nowUtc,
    String? partnerLabel,
  }) {
    final String cleanLang = languageCode == 'en' ? 'en' : 'it';
    final String cleanTheme = isNight ? 'dark' : 'light';
    final DateTime resolvedNow = nowUtc.toUtc();
    final bool discreetOnly = isDiscreetOnly(
      discreetHomeWidgets: discreetHomeWidgets,
      showFullDetailsOnLockScreen: showFullDetailsOnLockScreen,
    );
    final String? cleanInitial = (paired && !discreetOnly)
        ? extractPartnerInitial(partnerLabel)
        : null;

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

    DrawingWidgetSlot? drawingSlot;
    if (paired &&
        latestActiveDrawing != null &&
        !latestActiveDrawing.isArchived &&
        latestActiveDrawing.turns.isNotEmpty) {
      final DrawingTurn? lastTurn = latestActiveDrawing.latestTurn;
      drawingSlot = DrawingWidgetSlot(
        drawingId: latestActiveDrawing.drawingId,
        isMyTurn: latestActiveDrawing.isMyTurn,
        turnCount: latestActiveDrawing.turnCount,
        updatedAtEpochMs: latestActiveDrawing.updatedAtUtc
            .toUtc()
            .millisecondsSinceEpoch,
        hasPreviewImage: !discreetOnly,
        title: discreetOnly
            ? null
            : latestActiveDrawing.resolvedTitle(cleanLang),
        latestNote: discreetOnly ? null : lastTurn?.note,
        authorInitial: discreetOnly
            ? null
            : (lastTurn?.isFromLocalUser == true
                  ? (cleanLang == 'en' ? 'Y' : 'T')
                  : cleanInitial),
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
      partnerInitial: cleanInitial,
      countdown: slot,
      drawing: drawingSlot,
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
