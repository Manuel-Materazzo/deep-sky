import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';

/// Combined derived view state for the Home scene (`F-02`, `F-03`, `F-04`, `F-06`, `S2-CTR-02`, `S4-APP-01`, `S5-APP-01`).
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
    this.countdowns = const <SharedCountdown>[],
    this.homeCountdown,
    this.homeCountdownCelebratory = false,
    this.upcomingCountdowns = const <SharedCountdown>[],
    this.pastCountdowns = const <SharedCountdown>[],
  });

  final Map<String, String> slotStates;
  final CoupleRoomSnapshot? sharedSnapshot;
  final SkyPeriod skyPeriod;
  final CachedEventEntry? latestThought;
  final CachedEventEntry? unseenPartnerThought;
  final bool fromPartner;
  final SharedMoodArtifact? myTodayMood;
  final SharedMoodArtifact? partnerTodayMood;
  final List<SharedCountdown> countdowns;
  final SharedCountdown? homeCountdown;
  final bool homeCountdownCelebratory;
  final List<SharedCountdown> upcomingCountdowns;
  final List<SharedCountdown> pastCountdowns;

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
    bool isDownloadingUpdate = false,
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
    final Map<String, ({CachedEventEntry entry, SharedCountdown? countdown})>
    countdownLog =
        <String, ({CachedEventEntry entry, SharedCountdown? countdown})>{};
    final Set<String> deletedCountdownIds = <String>{};
    final Map<String, Set<String>> deletedTodoIdsByCountdown =
        <String, Set<String>>{};
    final Map<String, Set<String>> replacedBlobIdsByCountdown =
        <String, Set<String>>{};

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
      } else if (entry.payload.eventType == 'countdown_upsert') {
        final SharedCountdown? parsed = _parseCountdownUpsert(entry);
        if (parsed == null) {
          continue;
        }
        if (deletedCountdownIds.contains(parsed.countdownId)) {
          continue;
        }
        final Set<String> deletedTodos = deletedTodoIdsByCountdown.putIfAbsent(
          parsed.countdownId,
          () => <String>{},
        )..addAll(parsed.deletedTodoIds);
        final Set<String> replacedBlobs = replacedBlobIdsByCountdown
            .putIfAbsent(parsed.countdownId, () => <String>{});
        final existing = countdownLog[parsed.countdownId];
        if (existing == null) {
          countdownLog[parsed.countdownId] = (entry: entry, countdown: parsed);
        } else if (existing.countdown == null) {
          continue;
        } else if (_isNewerEntry(entry, existing.entry)) {
          final EncryptedBlobRef? prevCover = existing.countdown!.coverBlob;
          EncryptedBlobRef? nextCover = parsed.coverBlob;
          if (prevCover != null && prevCover.blobId != nextCover?.blobId) {
            replacedBlobs.add(prevCover.blobId);
          }
          if (nextCover != null && replacedBlobs.contains(nextCover.blobId)) {
            nextCover = prevCover;
          }
          final List<CountdownTodoItem> mergedTodos = _mergeTodosByUpdatedAtUtc(
            authoritativeList: parsed.todos,
            otherList: existing.countdown!.todos,
            deletedTodoIds: deletedTodos,
            keepMissingFromOther: _declaresTodoTombstones(entry),
          );
          countdownLog[parsed.countdownId] = (
            entry: entry,
            countdown: parsed.copyWith(
              coverBlob: nextCover,
              clearCoverBlob: nextCover == null,
              todos: mergedTodos,
            ),
          );
        } else {
          final EncryptedBlobRef? olderCover = parsed.coverBlob;
          final EncryptedBlobRef? currCover = existing.countdown!.coverBlob;
          if (olderCover != null && olderCover.blobId != currCover?.blobId) {
            replacedBlobs.add(olderCover.blobId);
          }
          final List<CountdownTodoItem> mergedTodos = _mergeTodosByUpdatedAtUtc(
            authoritativeList: existing.countdown!.todos,
            otherList: parsed.todos,
            deletedTodoIds: deletedTodos,
            keepMissingFromOther: _declaresTodoTombstones(existing.entry),
          );
          countdownLog[parsed.countdownId] = (
            entry: existing.entry,
            countdown: existing.countdown!.copyWith(todos: mergedTodos),
          );
        }
      } else if (entry.payload.eventType == 'countdown_delete') {
        final Object? rawId = entry.payload.body['countdownId'];
        if (rawId is! String || rawId.trim().isEmpty) {
          continue;
        }
        final String countdownId = rawId.trim();
        deletedCountdownIds.add(countdownId);
        countdownLog[countdownId] = (entry: entry, countdown: null);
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

    final List<SharedCountdown> allCountdowns =
        countdownLog.values
            .where((e) => e.countdown != null)
            .map((e) => e.countdown!)
            .toList(growable: false)
          ..sort((SharedCountdown a, SharedCountdown b) {
            final int cmp = a.targetAtUtc.compareTo(b.targetAtUtc);
            return cmp != 0 ? cmp : a.countdownId.compareTo(b.countdownId);
          });

    final List<SharedCountdown> celebratory =
        allCountdowns
            .where((SharedCountdown c) => c.isCelebratory(resolvedNowUtc))
            .toList(growable: false)
          ..sort(
            (SharedCountdown a, SharedCountdown b) =>
                b.targetAtUtc.compareTo(a.targetAtUtc),
          );
    final List<SharedCountdown> upcoming = allCountdowns
        .where((SharedCountdown c) => c.isUpcoming(resolvedNowUtc))
        .toList(growable: false);
    final List<SharedCountdown> past =
        allCountdowns
            .where((SharedCountdown c) => c.isPast(resolvedNowUtc))
            .toList(growable: false)
          ..sort(
            (SharedCountdown a, SharedCountdown b) =>
                b.targetAtUtc.compareTo(a.targetAtUtc),
          );

    final SharedCountdown? homeCountdown = celebratory.isNotEmpty
        ? celebratory.first
        : (upcoming.isNotEmpty ? upcoming.first : null);
    final bool homeCountdownCelebratory = celebratory.isNotEmpty;
    final List<SharedCountdown> activeUpcomingForList = <SharedCountdown>[
      ...celebratory,
      ...upcoming,
    ];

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
      countdowns: List<SharedCountdown>.unmodifiable(allCountdowns),
    );

    final bool isDecember = resolvedNowLocal.month == DateTime.december;
    final bool isNewYearWindow =
        (resolvedNowLocal.month == DateTime.december &&
            resolvedNowLocal.day == 31) ||
        (resolvedNowLocal.month == DateTime.january &&
            resolvedNowLocal.day <= 5);
    final String petState = isDownloadingUpdate
        ? 'download'
        : (isNewYearWindow
              ? 'new_year'
              : (isDecember ? 'christmas' : 'sleeping'));

    return SceneStateSnapshot(
      slotStates: <String, String>{
        'window': activeSky.manifestState,
        'floor_lamp': activeUnseenPartnerThought != null ? 'lit' : 'calm',
        'christmas_tree': isDecember ? 'visible' : 'hidden',
        'pet_sleeping': petState,
      },
      sharedSnapshot: sharedSnapshot,
      skyPeriod: activeSky,
      latestThought: latestThought,
      unseenPartnerThought: activeUnseenPartnerThought,
      fromPartner: fromPartner,
      myTodayMood: latestMyMoodArtifact,
      partnerTodayMood: latestPartnerMoodArtifact,
      countdowns: List<SharedCountdown>.unmodifiable(allCountdowns),
      homeCountdown: homeCountdown,
      homeCountdownCelebratory: homeCountdownCelebratory,
      upcomingCountdowns: List<SharedCountdown>.unmodifiable(
        activeUpcomingForList,
      ),
      pastCountdowns: List<SharedCountdown>.unmodifiable(past),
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

  static SharedCountdown? _parseCountdownUpsert(CachedEventEntry entry) {
    final Map<String, Object?> body = entry.payload.body;
    final Object? rawId = body['countdownId'];
    final Object? rawTitle = body['title'];
    final Object? rawTarget = body['targetAtUtc'];
    if (rawId is! String ||
        rawId.trim().isEmpty ||
        rawTitle is! String ||
        rawTarget is! String) {
      return null;
    }
    final String title = SharedCountdown.clampTitle(rawTitle);
    if (title.isEmpty) {
      return null;
    }
    final DateTime? targetAt = DateTime.tryParse(rawTarget)?.toUtc();
    if (targetAt == null) {
      return null;
    }
    final Object? rawEmoji = body['emoji'];
    final String emoji =
        (rawEmoji is String
            ? MoodEmojiUtils.extractSingleEmoji(rawEmoji.trim())
            : null) ??
        SharedCountdown.defaultEmoji;
    final Object? rawLocation = body['location'];
    final String? location = rawLocation is String
        ? SharedCountdown.clampLocation(rawLocation)
        : null;

    EncryptedBlobRef? coverBlob;
    final Object? rawBlob = body['coverBlob'];
    if (rawBlob is Map) {
      try {
        coverBlob = EncryptedBlobRef.fromJson(
          Map<String, Object?>.from(rawBlob),
        );
      } catch (_) {
        coverBlob = null;
      }
    }

    final List<CountdownTodoItem> todos = <CountdownTodoItem>[];
    final Object? rawTodos = body['todos'];
    if (rawTodos is List) {
      for (final Object? item in rawTodos) {
        if (item is Map) {
          try {
            final CountdownTodoItem parsed = CountdownTodoItem.fromJson(
              Map<String, Object?>.from(item),
            );
            if (parsed.id.isNotEmpty && parsed.text.isNotEmpty) {
              todos.add(parsed);
            }
          } catch (_) {
            // Skip malformed todo items defensively (`PD-19`).
          }
        }
      }
    }

    final List<String> deletedTodoIds = <String>[];
    final Object? rawDeletedTodoIds = body['deletedTodoIds'];
    if (rawDeletedTodoIds is List) {
      for (final Object? item in rawDeletedTodoIds) {
        if (item is String && item.trim().isNotEmpty) {
          deletedTodoIds.add(item.trim());
        }
      }
    }

    final DateTime updatedAt =
        (body['updatedAtUtc'] is String
            ? DateTime.tryParse(body['updatedAtUtc']! as String)?.toUtc()
            : null) ??
        entry.payload.createdAtClient.toUtc();

    return SharedCountdown(
      countdownId: rawId.trim(),
      title: title,
      emoji: emoji,
      location: location,
      targetAtUtc: targetAt,
      coverBlob: coverBlob,
      todos: List<CountdownTodoItem>.unmodifiable(todos),
      deletedTodoIds: List<String>.unmodifiable(deletedTodoIds),
      updatedAtUtc: updatedAt,
      authorDeviceId: entry.payload.authorDeviceId,
      authorMemberSlot: entry.payload.authorMemberSlot,
      seq: entry.seq,
    );
  }

  /// Whether a `countdown_upsert` was written by a client that records todo
  /// removals as explicit `deletedTodoIds` tombstones (`R35-15`, `PD-19`).
  ///
  /// Earlier S3-5 builds removed a todo by omitting it, so for their events the
  /// omission itself must still be read as a removal.
  static bool _declaresTodoTombstones(CachedEventEntry entry) =>
      entry.payload.body['deletedTodoIds'] is List;

  /// Merges per-item todo state by `updatedAtUtc` while respecting explicit
  /// [deletedTodoIds] (`R35-08`).
  ///
  /// When [keepMissingFromOther] is `true` (the authoritative event declares
  /// tombstones), items present only in [otherList] are concurrent partner
  /// additions and are kept. When `false` (legacy event), [authoritativeList]
  /// defines membership so legacy removals are not resurrected (`R35-15`).
  static List<CountdownTodoItem> _mergeTodosByUpdatedAtUtc({
    required List<CountdownTodoItem> authoritativeList,
    required List<CountdownTodoItem> otherList,
    required Set<String> deletedTodoIds,
    required bool keepMissingFromOther,
  }) {
    final Map<String, CountdownTodoItem> otherById =
        <String, CountdownTodoItem>{
          for (final CountdownTodoItem item in otherList) item.id: item,
        };
    final Set<String> seenIds = <String>{};
    final List<CountdownTodoItem> merged = <CountdownTodoItem>[];
    for (final CountdownTodoItem item in authoritativeList) {
      seenIds.add(item.id);
      if (deletedTodoIds.contains(item.id)) {
        continue;
      }
      final CountdownTodoItem? otherItem = otherById[item.id];
      if (otherItem != null &&
          otherItem.updatedAtUtc.isAfter(item.updatedAtUtc)) {
        merged.add(otherItem);
      } else {
        merged.add(item);
      }
    }
    if (!keepMissingFromOther) {
      return List<CountdownTodoItem>.unmodifiable(merged);
    }
    for (final CountdownTodoItem otherItem in otherList) {
      if (!seenIds.contains(otherItem.id) &&
          !deletedTodoIds.contains(otherItem.id)) {
        seenIds.add(otherItem.id);
        merged.add(otherItem);
      }
    }
    return List<CountdownTodoItem>.unmodifiable(merged);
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
