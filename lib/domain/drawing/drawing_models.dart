import 'package:deep_sky/domain/countdown/countdown_models.dart';

/// Lifecycle status of a collaborative turn-based drawing (`F-05`, `ADR-0016`).
enum DrawingStatus {
  active,
  archived;

  bool get isArchived => this == DrawingStatus.archived;
}

/// A single turn layer inside a collaborative drawing (`F-05`, `F-15`, `ADR-0016`).
///
/// Each turn references its own transparent `1024×1024` RGBA PNG E2EE blob so
/// slideshow replay is pixel-accurate, over-drawing is non-destructive, and
/// cardless widgets can float the composite artwork directly over wallpaper.
class DrawingTurn {
  const DrawingTurn({
    required this.turnId,
    required this.turnIndex,
    required this.layerBlob,
    required this.createdAtUtc,
    required this.authorDeviceId,
    this.authorMemberSlot,
    this.note,
    this.seq,
    this.isFromLocalUser = false,
  });

  static const int maxNoteLength = 60;

  final String turnId;
  final int turnIndex;
  final EncryptedBlobRef layerBlob;
  final DateTime createdAtUtc;
  final String authorDeviceId;
  final String? authorMemberSlot;
  final String? note;
  final int? seq;
  final bool isFromLocalUser;

  static String? clampNote(String? raw) {
    if (raw == null) {
      return null;
    }
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.length <= maxNoteLength) {
      return trimmed;
    }
    return trimmed.substring(0, maxNoteLength).trimRight();
  }

  DrawingTurn copyWith({
    int? turnIndex,
    bool? isFromLocalUser,
    int? seq,
  }) {
    return DrawingTurn(
      turnId: turnId,
      turnIndex: turnIndex ?? this.turnIndex,
      layerBlob: layerBlob,
      createdAtUtc: createdAtUtc,
      authorDeviceId: authorDeviceId,
      authorMemberSlot: authorMemberSlot,
      note: note,
      seq: seq ?? this.seq,
      isFromLocalUser: isFromLocalUser ?? this.isFromLocalUser,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'turnId': turnId,
    'turnIndex': turnIndex,
    'layerBlob': layerBlob.toJson(),
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'authorDeviceId': authorDeviceId,
    if (authorMemberSlot != null) 'authorMemberSlot': authorMemberSlot,
    if (note != null && note!.isNotEmpty) 'note': note,
    if (seq != null) 'seq': seq,
  };

  factory DrawingTurn.fromJson(Map<String, Object?> json) {
    final Object? rawBlob = json['layerBlob'];
    if (rawBlob is! Map) {
      throw const FormatException('Missing layerBlob in DrawingTurn.');
    }
    return DrawingTurn(
      turnId: json['turnId'] as String,
      turnIndex: (json['turnIndex'] as num?)?.toInt() ?? 1,
      layerBlob: EncryptedBlobRef.fromJson(Map<String, Object?>.from(rawBlob)),
      createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
      authorDeviceId: json['authorDeviceId'] as String? ?? '',
      authorMemberSlot: json['authorMemberSlot'] as String?,
      note: clampNote(json['note'] as String?),
      seq: (json['seq'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DrawingTurn &&
          runtimeType == other.runtimeType &&
          turnId == other.turnId &&
          turnIndex == other.turnIndex &&
          layerBlob == other.layerBlob &&
          createdAtUtc.toUtc() == other.createdAtUtc.toUtc() &&
          authorDeviceId == other.authorDeviceId &&
          authorMemberSlot == other.authorMemberSlot &&
          note == other.note &&
          seq == other.seq &&
          isFromLocalUser == other.isFromLocalUser;

  @override
  int get hashCode => Object.hash(
    turnId,
    turnIndex,
    layerBlob,
    createdAtUtc.toUtc(),
    authorDeviceId,
    authorMemberSlot,
    note,
    seq,
    isFromLocalUser,
  );
}

/// Shared E2EE turn-based drawing aggregate (`F-05`, `F-15`, `ADR-0016`).
class SharedDrawing {
  const SharedDrawing({
    required this.drawingId,
    required this.turns,
    required this.updatedAtUtc,
    this.title,
    this.status = DrawingStatus.active,
  });

  static const int maxTitleLength = 40;
  static const int canvasPixelSize = 1024;
  static const int maxPhotoStickerSize = 512;

  final String drawingId;
  final String? title;
  final List<DrawingTurn> turns;
  final DrawingStatus status;
  final DateTime updatedAtUtc;

  bool get isArchived => status.isArchived;

  int get turnCount => turns.length;

  DrawingTurn? get latestTurn => turns.isNotEmpty ? turns.last : null;

  /// Soft turn indicator (`P-02`): true when the partner drew the most recent turn.
  /// Never blocks either partner from adding another turn.
  bool get isMyTurn {
    final DrawingTurn? last = latestTurn;
    if (last == null) {
      return true;
    }
    return !last.isFromLocalUser;
  }

  /// Resolves the drawing title with a calm localized fallback when omitted on Turn 1.
  String resolvedTitle(String languageCode) {
    final String clean = title?.trim() ?? '';
    if (clean.isNotEmpty) {
      return clean;
    }
    final DateTime localDate =
        (turns.isNotEmpty ? turns.first.createdAtUtc : updatedAtUtc).toLocal();
    final String day = localDate.day.toString();
    const List<String> monthsIt = <String>[
      'Gen',
      'Feb',
      'Mar',
      'Apr',
      'Mag',
      'Giu',
      'Lug',
      'Ago',
      'Set',
      'Ott',
      'Nov',
      'Dic',
    ];
    const List<String> monthsEn = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final String month = (languageCode == 'en'
        ? monthsEn
        : monthsIt)[localDate.month - 1];
    return languageCode == 'en' ? 'Sketch $month $day' : 'Schizzo $day $month';
  }

  static String? clampTitle(String? raw) {
    if (raw == null) {
      return null;
    }
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.length <= maxTitleLength) {
      return trimmed;
    }
    return trimmed.substring(0, maxTitleLength).trimRight();
  }

  List<String> get allBlobIds => turns
      .map((DrawingTurn t) => t.layerBlob.blobId)
      .where((String id) => id.isNotEmpty)
      .toList(growable: false);

  SharedDrawing copyWith({
    String? title,
    List<DrawingTurn>? turns,
    DrawingStatus? status,
    DateTime? updatedAtUtc,
  }) {
    return SharedDrawing(
      drawingId: drawingId,
      title: title ?? this.title,
      turns: turns ?? this.turns,
      status: status ?? this.status,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'drawingId': drawingId,
    if (title != null && title!.isNotEmpty) 'title': title,
    'status': status.name,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'turns': turns
        .map((DrawingTurn t) => t.toJson())
        .toList(growable: false),
  };

  factory SharedDrawing.fromJson(Map<String, Object?> json) {
    final Object? rawTurns = json['turns'];
    final List<DrawingTurn> parsedTurns = <DrawingTurn>[];
    if (rawTurns is List) {
      for (final Object? item in rawTurns) {
        if (item is Map) {
          try {
            parsedTurns.add(
              DrawingTurn.fromJson(Map<String, Object?>.from(item)),
            );
          } catch (_) {
            // Skip malformed turn entries defensively (`PD-19`).
          }
        }
      }
    }
    final String rawStatus = (json['status'] as String?) ?? 'active';
    return SharedDrawing(
      drawingId: json['drawingId'] as String,
      title: clampTitle(json['title'] as String?),
      status: rawStatus == 'archived'
          ? DrawingStatus.archived
          : DrawingStatus.active,
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
      turns: List<DrawingTurn>.unmodifiable(parsedTurns),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedDrawing &&
          runtimeType == other.runtimeType &&
          drawingId == other.drawingId &&
          title == other.title &&
          status == other.status &&
          updatedAtUtc.toUtc() == other.updatedAtUtc.toUtc() &&
          _listEquals(turns, other.turns);

  @override
  int get hashCode => Object.hash(
    drawingId,
    title,
    status,
    updatedAtUtc.toUtc(),
    Object.hashAll(turns),
  );

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
