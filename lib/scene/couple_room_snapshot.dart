import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:material_ui/material_ui.dart';

/// Shared, E2EE-syncable couple room snapshot (`schemaVersion = 1`, `S2-CTR-02`, `S4-CTR-01`, `AR-03`).
///
/// By contract (`P-02`, `P-07`, `S-05`), this model contains **only** objective shared
/// couple artifacts and NEVER includes read receipts (`lastSeenEventSeq`),
/// online presence, or inactivity counters.
class SharedThoughtArtifact {
  const SharedThoughtArtifact({
    required this.envelopeId,
    required this.authorDeviceId,
    required this.createdAtUtc,
    this.seq,
    this.note,
    this.authorMemberSlot,
  });

  final String envelopeId;
  final int? seq;
  final String authorDeviceId;
  final DateTime createdAtUtc;
  final String? note;
  final String? authorMemberSlot;

  Map<String, Object?> toJson() => <String, Object?>{
    'envelopeId': envelopeId,
    'seq': seq,
    'authorDeviceId': authorDeviceId,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    if (note != null && note!.isNotEmpty) 'note': note,
    if (authorMemberSlot != null) 'authorMemberSlot': authorMemberSlot,
  };

  factory SharedThoughtArtifact.fromJson(Map<String, Object?> json) {
    return SharedThoughtArtifact(
      envelopeId: json['envelopeId'] as String,
      seq: json['seq'] as int?,
      authorDeviceId: json['authorDeviceId'] as String,
      createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
      note: json['note'] as String?,
      authorMemberSlot: json['authorMemberSlot'] as String?,
    );
  }
}

/// Shared mood-of-the-day artifact for a single partner (`F-04`, `S4-CTR-01`, `ADR-0013`).
class SharedMoodArtifact {
  const SharedMoodArtifact({
    required this.envelopeId,
    required this.authorDeviceId,
    required this.createdAtUtc,
    required this.presetKey,
    required this.emoji,
    this.seq,
    this.authorMemberSlot,
    this.customLabel,
  });

  final String envelopeId;
  final int? seq;
  final String authorDeviceId;
  final String? authorMemberSlot;
  final DateTime createdAtUtc;
  final String presetKey;
  final String emoji;
  final String? customLabel;

  bool get isCustom => presetKey == MoodPreset.customWireKey;

  MoodPreset? get preset => MoodPreset.fromWireKey(presetKey);

  Color get ambientTintColor => preset?.tintColor ?? MoodPreset.customTintColor;

  String resolvedLabel(String languageCode) {
    final MoodPreset? matched = preset;
    if (matched != null) {
      return matched.localizedLabel(languageCode);
    }
    final String clean = customLabel?.trim() ?? '';
    if (clean.isNotEmpty) {
      return clean;
    }
    return languageCode == 'it' ? 'Su misura' : 'Custom';
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'envelopeId': envelopeId,
    if (seq != null) 'seq': seq,
    'authorDeviceId': authorDeviceId,
    if (authorMemberSlot != null) 'authorMemberSlot': authorMemberSlot,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'presetKey': presetKey,
    'emoji': emoji,
    if (customLabel != null && customLabel!.isNotEmpty)
      'customLabel': customLabel,
  };

  factory SharedMoodArtifact.fromJson(Map<String, Object?> json) {
    return SharedMoodArtifact(
      envelopeId: json['envelopeId'] as String,
      seq: json['seq'] as int?,
      authorDeviceId: json['authorDeviceId'] as String,
      authorMemberSlot: json['authorMemberSlot'] as String?,
      createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
      presetKey: json['presetKey'] as String,
      emoji: json['emoji'] as String,
      customLabel: json['customLabel'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedMoodArtifact &&
          runtimeType == other.runtimeType &&
          envelopeId == other.envelopeId &&
          seq == other.seq &&
          authorDeviceId == other.authorDeviceId &&
          authorMemberSlot == other.authorMemberSlot &&
          createdAtUtc.toUtc() == other.createdAtUtc.toUtc() &&
          presetKey == other.presetKey &&
          emoji == other.emoji &&
          customLabel == other.customLabel;

  @override
  int get hashCode => Object.hash(
    envelopeId,
    seq,
    authorDeviceId,
    authorMemberSlot,
    createdAtUtc.toUtc(),
    presetKey,
    emoji,
    customLabel,
  );
}

class CoupleRoomSnapshot {
  const CoupleRoomSnapshot({
    this.schemaVersion = currentSchemaVersion,
    required this.coupleId,
    required this.lastEventSeq,
    this.latestThought,
    this.todayMoods = const <String, SharedMoodArtifact>{},
    this.countdowns = const <SharedCountdown>[],
    this.drawings = const <SharedDrawing>[],
  });

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String coupleId;
  final int lastEventSeq;
  final SharedThoughtArtifact? latestThought;
  final Map<String, SharedMoodArtifact> todayMoods;
  final List<SharedCountdown> countdowns;
  final List<SharedDrawing> drawings;

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'coupleId': coupleId,
    'lastEventSeq': lastEventSeq,
    if (latestThought != null) 'latestThought': latestThought!.toJson(),
    if (todayMoods.isNotEmpty)
      'todayMoods': <String, Object?>{
        for (final MapEntry<String, SharedMoodArtifact> entry
            in todayMoods.entries)
          entry.key: entry.value.toJson(),
      },
    if (countdowns.isNotEmpty)
      'countdowns': countdowns
          .map((SharedCountdown c) => c.toJson())
          .toList(growable: false),
    if (drawings.isNotEmpty)
      'drawings': drawings
          .map((SharedDrawing d) => d.toJson())
          .toList(growable: false),
  };

  factory CoupleRoomSnapshot.fromJson(Map<String, Object?> json) {
    final Object? rawThought = json['latestThought'];
    final Object? rawMoods = json['todayMoods'];
    final Map<String, SharedMoodArtifact> parsedMoods =
        <String, SharedMoodArtifact>{};
    if (rawMoods is Map) {
      for (final MapEntry<Object?, Object?> entry in rawMoods.entries) {
        final Object? key = entry.key;
        final Object? value = entry.value;
        if (key is String && value is Map) {
          try {
            parsedMoods[key] = SharedMoodArtifact.fromJson(
              Map<String, Object?>.from(value),
            );
          } catch (_) {
            // Skip malformed mood entries defensively (`PD-19`).
          }
        }
      }
    }
    final Object? rawCountdowns = json['countdowns'];
    final List<SharedCountdown> parsedCountdowns = <SharedCountdown>[];
    if (rawCountdowns is List) {
      for (final Object? item in rawCountdowns) {
        if (item is Map) {
          try {
            final SharedCountdown countdown = SharedCountdown.fromJson(
              Map<String, Object?>.from(item),
            );
            if (countdown.countdownId.isNotEmpty &&
                countdown.title.isNotEmpty) {
              parsedCountdowns.add(countdown);
            }
          } catch (_) {
            // Skip malformed countdown entries defensively (`PD-19`).
          }
        }
      }
    }
    final Object? rawDrawings = json['drawings'];
    final List<SharedDrawing> parsedDrawings = <SharedDrawing>[];
    if (rawDrawings is List) {
      for (final Object? item in rawDrawings) {
        if (item is Map) {
          try {
            final SharedDrawing drawing = SharedDrawing.fromJson(
              Map<String, Object?>.from(item),
            );
            if (drawing.drawingId.isNotEmpty && drawing.turns.isNotEmpty) {
              parsedDrawings.add(drawing);
            }
          } catch (_) {
            // Skip malformed drawing entries defensively (`PD-19`).
          }
        }
      }
    }
    return CoupleRoomSnapshot(
      schemaVersion: json['schemaVersion'] as int? ?? currentSchemaVersion,
      coupleId: json['coupleId'] as String? ?? '',
      lastEventSeq: json['lastEventSeq'] as int? ?? 0,
      latestThought: rawThought is Map
          ? SharedThoughtArtifact.fromJson(
              Map<String, Object?>.from(rawThought),
            )
          : null,
      todayMoods: Map<String, SharedMoodArtifact>.unmodifiable(parsedMoods),
      countdowns: List<SharedCountdown>.unmodifiable(parsedCountdowns),
      drawings: List<SharedDrawing>.unmodifiable(parsedDrawings),
    );
  }
}
