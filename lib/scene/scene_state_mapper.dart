import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';

/// Combined derived view state for the Home scene (`F-02`, `F-03`, `F-04`, `S2-CTR-02`, `S4-APP-01`).
///
/// Keeps [sharedSnapshot] (objective shared artifacts) strictly separated from
/// device-local unseen/lamp visibility and local sky period (`P-07`, `S-05`).
class SceneStateSnapshot {
  const SceneStateSnapshot({
    required this.slotStates,
    this.sharedSnapshot,
    this.skyPeriod = SkyPeriod.night,
    this.latestThought,
    this.unseenPartnerThought,
    this.fromPartner = false,
    this.myTodayMood,
    this.partnerTodayMood,
  });

  final Map<String, String> slotStates;
  final CoupleRoomSnapshot? sharedSnapshot;
  final SkyPeriod skyPeriod;
  final CachedEventEntry? latestThought;
  final CachedEventEntry? unseenPartnerThought;
  final bool fromPartner;
  final SharedMoodArtifact? myTodayMood;
  final SharedMoodArtifact? partnerTodayMood;

  /// Active mood used for the calm couch ambient accent (`S4-D02`):
  /// prefers the partner's mood today, falling back to own mood today.
  SharedMoodArtifact? get activeRoomMood => partnerTodayMood ?? myTodayMood;

  /// All active moods today (partner and self) to render together in the room (`S4-D02`).
  List<SharedMoodArtifact> get activeRoomMoods => <SharedMoodArtifact>[
    ?partnerTodayMood,
    ?myTodayMood,
  ];

  /// Whether the "light left on" (`floor_lamp: lit`) is currently glowing (`F-03`).
  bool get floorLampLit => slotStates['floor_lamp'] == 'lit';

  /// Whether there is an unseen partner thought received within 6 hours (`S2-CTR-02`).
  bool get hasUnseenRecentPartnerThought => unseenPartnerThought != null;

  /// Legacy compatibility alias for M2 pilot tests.
  bool get windowLit => floorLampLit || slotStates['window'] == 'lit';
}

class SceneStateMapper {
  const SceneStateMapper();

  /// Active window for displaying the `"<Partner> ti ha pensato"` + `"Ricambia"` banner
  /// and illuminating `floor_lamp: lit` (`S2-CTR-02`, `S2-APP-03`).
  static const Duration thoughtGlowWindow = Duration(hours: 6);

  /// Resolves whether [entry] belongs to the local partner per `ADR-0013` (`IR-02`):
  /// 1. Compare `authorMemberSlot` vs `localMemberSlot` when both are known;
  /// 2. Else resolve `authorDeviceId` / `senderDeviceId` via [deviceSlots];
  /// 3. Fallback to `deviceId` comparison for legacy `n-1` events without slots.
  static bool isEntryAuthoredByLocalUser({
    required CachedEventEntry entry,
    required String? localDeviceId,
    String? localMemberSlot,
    Map<String, String> deviceSlots = const <String, String>{},
  }) {
    if (localMemberSlot != null) {
      final String? eventSlot =
          entry.payload.authorMemberSlot ??
          deviceSlots[entry.payload.authorDeviceId] ??
          deviceSlots[entry.senderDeviceId];
      if (eventSlot != null) {
        return eventSlot == localMemberSlot;
      }
    }
    if (localDeviceId == null || localDeviceId.isEmpty) {
      return false;
    }
    return entry.payload.authorDeviceId == localDeviceId ||
        entry.senderDeviceId == localDeviceId;
  }

  SceneStateSnapshot derive({
    required List<CachedEventEntry> events,
    required String localDeviceId,
    String coupleId = '',
    String? localMemberSlot,
    Map<String, String> deviceSlots = const <String, String>{},
    LocalSceneViewState localViewState = const LocalSceneViewState(),
    DateTime? nowUtc,
    DateTime? nowLocal,
  }) {
    final DateTime resolvedNowUtc = (nowUtc ?? DateTime.now().toUtc()).toUtc();
    final DateTime resolvedNowLocal = nowLocal ?? DateTime.now();
    final SkyPeriod activeSky = localViewState.skyPreference.resolvePeriod(
      resolvedNowLocal,
    );

    final DateTime todayLocal = DateTime(
      resolvedNowLocal.year,
      resolvedNowLocal.month,
      resolvedNowLocal.day,
    );

    int maxSeq = 0;
    CachedEventEntry? latestThought;
    CachedEventEntry? latestPartnerThought;
    CachedEventEntry? latestMyMoodEntry;
    SharedMoodArtifact? latestMyMoodArtifact;
    CachedEventEntry? latestPartnerMoodEntry;
    SharedMoodArtifact? latestPartnerMoodArtifact;

    for (final CachedEventEntry entry in events) {
      if (entry.seq != null && entry.seq! > maxSeq) {
        maxSeq = entry.seq!;
      }
      if (entry.payload.eventType == 'thinking_of_you') {
        if (latestThought == null ||
            entry.payload.createdAtClient.isAfter(
              latestThought.payload.createdAtClient,
            )) {
          latestThought = entry;
        }
        final bool isMine = isEntryAuthoredByLocalUser(
          entry: entry,
          localDeviceId: localDeviceId,
          localMemberSlot: localMemberSlot,
          deviceSlots: deviceSlots,
        );
        if (!isMine) {
          if (latestPartnerThought == null ||
              entry.payload.createdAtClient.isAfter(
                latestPartnerThought.payload.createdAtClient,
              )) {
            latestPartnerThought = entry;
          }
        }
      } else if (entry.payload.eventType == 'mood_of_the_day') {
        final DateTime localCreated = entry.payload.createdAtClient.toLocal();
        final bool isToday =
            localCreated.year == todayLocal.year &&
            localCreated.month == todayLocal.month &&
            localCreated.day == todayLocal.day;
        if (!isToday) {
          continue;
        }
        final SharedMoodArtifact? parsedMood = _parseMoodArtifact(entry);
        if (parsedMood == null) {
          continue;
        }
        final bool isMine = isEntryAuthoredByLocalUser(
          entry: entry,
          localDeviceId: localDeviceId,
          localMemberSlot: localMemberSlot,
          deviceSlots: deviceSlots,
        );
        if (isMine) {
          if (_isNewerEntry(entry, latestMyMoodEntry)) {
            latestMyMoodEntry = entry;
            latestMyMoodArtifact = parsedMood;
          }
        } else {
          if (_isNewerEntry(entry, latestPartnerMoodEntry)) {
            latestPartnerMoodEntry = entry;
            latestPartnerMoodArtifact = parsedMood;
          }
        }
      }
    }

    final CachedEventEntry? activeUnseenPartnerThought =
        _isUnseenAndWithinWindow(
          entry: latestPartnerThought,
          localViewState: localViewState,
          nowUtc: resolvedNowUtc,
        )
        ? latestPartnerThought
        : null;

    final bool fromPartner =
        latestThought != null &&
        !isEntryAuthoredByLocalUser(
          entry: latestThought,
          localDeviceId: localDeviceId,
          localMemberSlot: localMemberSlot,
          deviceSlots: deviceSlots,
        );

    final Map<String, SharedMoodArtifact> todayMoods =
        <String, SharedMoodArtifact>{};
    if (latestMyMoodEntry != null && latestMyMoodArtifact != null) {
      final String key =
          latestMyMoodArtifact.authorMemberSlot ??
          deviceSlots[latestMyMoodArtifact.authorDeviceId] ??
          deviceSlots[latestMyMoodEntry.senderDeviceId] ??
          latestMyMoodArtifact.authorDeviceId;
      todayMoods[key] = latestMyMoodArtifact;
    }
    if (latestPartnerMoodEntry != null && latestPartnerMoodArtifact != null) {
      final String key =
          latestPartnerMoodArtifact.authorMemberSlot ??
          deviceSlots[latestPartnerMoodArtifact.authorDeviceId] ??
          deviceSlots[latestPartnerMoodEntry.senderDeviceId] ??
          latestPartnerMoodArtifact.authorDeviceId;
      todayMoods[key] = latestPartnerMoodArtifact;
    }

    final Object? rawNote = latestThought?.payload.body['note'];
    final CoupleRoomSnapshot sharedSnapshot = CoupleRoomSnapshot(
      coupleId: coupleId,
      lastEventSeq: maxSeq,
      latestThought: latestThought == null
          ? null
          : SharedThoughtArtifact(
              envelopeId: latestThought.envelopeId,
              seq: latestThought.seq,
              authorDeviceId: latestThought.payload.authorDeviceId,
              createdAtUtc: latestThought.payload.createdAtClient,
              note: rawNote is String && rawNote.isNotEmpty ? rawNote : null,
              authorMemberSlot: latestThought.payload.authorMemberSlot,
            ),
      todayMoods: Map<String, SharedMoodArtifact>.unmodifiable(todayMoods),
    );

    return SceneStateSnapshot(
      slotStates: <String, String>{
        'window': activeSky.manifestState,
        'floor_lamp': activeUnseenPartnerThought != null ? 'lit' : 'calm',
      },
      sharedSnapshot: sharedSnapshot,
      skyPeriod: activeSky,
      latestThought: latestThought,
      unseenPartnerThought: activeUnseenPartnerThought,
      fromPartner: fromPartner,
      myTodayMood: latestMyMoodArtifact,
      partnerTodayMood: latestPartnerMoodArtifact,
    );
  }

  static bool _isNewerEntry(
    CachedEventEntry candidate,
    CachedEventEntry? current,
  ) {
    if (current == null) {
      return true;
    }
    if (candidate.payload.createdAtClient.isAfter(
      current.payload.createdAtClient,
    )) {
      return true;
    }
    if (candidate.payload.createdAtClient.isBefore(
      current.payload.createdAtClient,
    )) {
      return false;
    }
    return (candidate.seq ?? 0) >= (current.seq ?? 0);
  }

  static SharedMoodArtifact? _parseMoodArtifact(CachedEventEntry entry) {
    final Object? rawPreset = entry.payload.body['presetKey'];
    if (rawPreset is! String || rawPreset.trim().isEmpty) {
      return null;
    }
    final String presetKey = rawPreset.trim();
    final MoodPreset? matchedPreset = MoodPreset.fromWireKey(presetKey);
    final Object? rawEmoji = entry.payload.body['emoji'];
    // R34-03: never trust the wire length; keep a single emoji grapheme only.
    final String emoji =
        (rawEmoji is String
            ? MoodEmojiUtils.extractSingleEmoji(rawEmoji.trim())
            : null) ??
        matchedPreset?.emoji ??
        '';
    if (emoji.isEmpty) {
      return null;
    }
    String? customLabel;
    if (presetKey == MoodPreset.customWireKey) {
      final Object? rawLabel = entry.payload.body['customLabel'];
      if (rawLabel is String) {
        final String clamped = MoodPreset.clampCustomLabel(rawLabel);
        if (clamped.isNotEmpty) {
          customLabel = clamped;
        }
      }
    }
    return SharedMoodArtifact(
      envelopeId: entry.envelopeId,
      seq: entry.seq,
      authorDeviceId: entry.payload.authorDeviceId,
      authorMemberSlot: entry.payload.authorMemberSlot,
      createdAtUtc: entry.payload.createdAtClient,
      presetKey: presetKey,
      emoji: emoji,
      customLabel: customLabel,
    );
  }

  static bool _isUnseenAndWithinWindow({
    required CachedEventEntry? entry,
    required LocalSceneViewState localViewState,
    required DateTime nowUtc,
  }) {
    if (entry == null) {
      return false;
    }
    final Duration age = nowUtc.difference(
      entry.payload.createdAtClient.toUtc(),
    );
    if (age >= thoughtGlowWindow || age < const Duration(minutes: -5)) {
      return false;
    }
    if (entry.seq != null) {
      return entry.seq! > localViewState.lastSeenEventSeq;
    }
    return entry.envelopeId != localViewState.lastSeenThoughtEnvelopeId;
  }
}
