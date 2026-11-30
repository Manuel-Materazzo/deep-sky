/// Reference to an E2EE binary blob stored via `/api/v1/blobs/{blobId}` (`ADR-0014`, `S5-CTR-01`).
class EncryptedBlobRef {
  const EncryptedBlobRef({
    required this.blobId,
    required this.keyEpoch,
    required this.nonceBase64,
    required this.sha256Ciphertext,
    required this.mimeType,
    required this.sizeBytes,
  });

  final String blobId;
  final int keyEpoch;
  final String nonceBase64;
  final String sha256Ciphertext;
  final String mimeType;
  final int sizeBytes;

  Map<String, Object?> toJson() => <String, Object?>{
    'blobId': blobId,
    'keyEpoch': keyEpoch,
    'nonceBase64': nonceBase64,
    'sha256Ciphertext': sha256Ciphertext,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
  };

  factory EncryptedBlobRef.fromJson(Map<String, Object?> json) {
    return EncryptedBlobRef(
      blobId: json['blobId'] as String,
      keyEpoch: (json['keyEpoch'] as num).toInt(),
      nonceBase64: json['nonceBase64'] as String,
      sha256Ciphertext: json['sha256Ciphertext'] as String,
      mimeType: json['mimeType'] as String? ?? 'image/jpeg',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EncryptedBlobRef &&
          runtimeType == other.runtimeType &&
          blobId == other.blobId &&
          keyEpoch == other.keyEpoch &&
          nonceBase64 == other.nonceBase64 &&
          sha256Ciphertext == other.sha256Ciphertext &&
          mimeType == other.mimeType &&
          sizeBytes == other.sizeBytes;

  @override
  int get hashCode => Object.hash(
    blobId,
    keyEpoch,
    nonceBase64,
    sha256Ciphertext,
    mimeType,
    sizeBytes,
  );
}

/// Shared checklist item inside a Countdown (`F-06`, `S5-D02`, `ADR-0014`).
class CountdownTodoItem {
  const CountdownTodoItem({
    required this.id,
    required this.text,
    required this.done,
    required this.updatedAtUtc,
  });

  static const int maxTextLength = 120;

  final String id;
  final String text;
  final bool done;
  final DateTime updatedAtUtc;

  static String clampText(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.length <= maxTextLength) {
      return trimmed;
    }
    return trimmed.substring(0, maxTextLength).trimRight();
  }

  CountdownTodoItem copyWith({
    String? id,
    String? text,
    bool? done,
    DateTime? updatedAtUtc,
  }) {
    return CountdownTodoItem(
      id: id ?? this.id,
      text: text ?? this.text,
      done: done ?? this.done,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'text': text,
    'done': done,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
  };

  factory CountdownTodoItem.fromJson(Map<String, Object?> json) {
    return CountdownTodoItem(
      id: json['id'] as String,
      text: clampText(json['text'] as String? ?? ''),
      done: json['done'] as bool? ?? false,
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CountdownTodoItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          text == other.text &&
          done == other.done &&
          updatedAtUtc.toUtc() == other.updatedAtUtc.toUtc();

  @override
  int get hashCode => Object.hash(id, text, done, updatedAtUtc.toUtc());
}

/// Shared E2EE Countdown artifact (`F-06`, `S5-CTR-01`, `ADR-0014`).
class SharedCountdown {
  const SharedCountdown({
    required this.countdownId,
    required this.title,
    required this.emoji,
    required this.targetAtUtc,
    required this.updatedAtUtc,
    required this.authorDeviceId,
    this.location,
    this.coverBlob,
    this.todos = const <CountdownTodoItem>[],
    this.deletedTodoIds = const <String>[],
    this.authorMemberSlot,
    this.seq,
  });

  static const int maxTitleLength = 60;
  static const int maxLocationLength = 80;
  static const Duration celebratoryWindow = Duration(hours: 24);
  static const String defaultEmoji = '✨';

  final String countdownId;
  final String title;
  final String emoji;
  final String? location;
  final DateTime targetAtUtc;
  final EncryptedBlobRef? coverBlob;
  final List<CountdownTodoItem> todos;
  final List<String> deletedTodoIds;
  final DateTime updatedAtUtc;
  final String authorDeviceId;
  final String? authorMemberSlot;
  final int? seq;

  static String clampTitle(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.length <= maxTitleLength) {
      return trimmed;
    }
    return trimmed.substring(0, maxTitleLength).trimRight();
  }

  static String? clampLocation(String? raw) {
    if (raw == null) {
      return null;
    }
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.length <= maxLocationLength) {
      return trimmed;
    }
    return trimmed.substring(0, maxLocationLength).trimRight();
  }

  int get completedTodoCount =>
      todos.where((CountdownTodoItem t) => t.done).length;

  int get totalTodoCount => todos.length;

  bool isUpcoming(DateTime nowUtc) =>
      targetAtUtc.toUtc().isAfter(nowUtc.toUtc());

  bool isCelebratory(DateTime nowUtc) {
    final DateTime now = nowUtc.toUtc();
    final DateTime target = targetAtUtc.toUtc();
    if (target.isAfter(now)) {
      return false;
    }
    return now.difference(target) <= celebratoryWindow;
  }

  bool isPast(DateTime nowUtc) {
    final DateTime now = nowUtc.toUtc();
    final DateTime target = targetAtUtc.toUtc();
    return !target.isAfter(now) && now.difference(target) > celebratoryWindow;
  }

  SharedCountdown copyWith({
    String? title,
    String? emoji,
    String? location,
    bool clearLocation = false,
    DateTime? targetAtUtc,
    EncryptedBlobRef? coverBlob,
    bool clearCoverBlob = false,
    List<CountdownTodoItem>? todos,
    DateTime? updatedAtUtc,
    String? authorDeviceId,
    String? authorMemberSlot,
    int? seq,
  }) {
    return SharedCountdown(
      countdownId: countdownId,
      title: title ?? this.title,
      emoji: emoji ?? this.emoji,
      location: clearLocation ? null : (location ?? this.location),
      targetAtUtc: targetAtUtc ?? this.targetAtUtc,
      coverBlob: clearCoverBlob ? null : (coverBlob ?? this.coverBlob),
      todos: todos ?? this.todos,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      authorDeviceId: authorDeviceId ?? this.authorDeviceId,
      authorMemberSlot: authorMemberSlot ?? this.authorMemberSlot,
      seq: seq ?? this.seq,
    );
  }

  Map<String, Object?> toEventBodyJson() => <String, Object?>{
    'countdownId': countdownId,
    'title': title,
    'emoji': emoji,
    if (location != null && location!.isNotEmpty) 'location': location,
    'targetAtUtc': targetAtUtc.toUtc().toIso8601String(),
    if (coverBlob != null) 'coverBlob': coverBlob!.toJson(),
    'todos': todos
        .map((CountdownTodoItem t) => t.toJson())
        .toList(growable: false),
    // Always present (even empty) so receivers know this event records removals
    // as tombstones rather than by omission (`R35-15`, `PD-19`).
    'deletedTodoIds': deletedTodoIds,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
  };

  Map<String, Object?> toJson() => <String, Object?>{
    ...toEventBodyJson(),
    'authorDeviceId': authorDeviceId,
    if (authorMemberSlot != null) 'authorMemberSlot': authorMemberSlot,
    if (seq != null) 'seq': seq,
  };

  factory SharedCountdown.fromJson(Map<String, Object?> json) {
    final Object? rawBlob = json['coverBlob'];
    final Object? rawTodos = json['todos'];
    final List<CountdownTodoItem> parsedTodos = <CountdownTodoItem>[];
    if (rawTodos is List) {
      for (final Object? item in rawTodos) {
        if (item is Map) {
          try {
            final CountdownTodoItem todo = CountdownTodoItem.fromJson(
              Map<String, Object?>.from(item),
            );
            if (todo.id.isNotEmpty && todo.text.isNotEmpty) {
              parsedTodos.add(todo);
            }
          } catch (_) {
            // Skip malformed todo items defensively (`PD-19`).
          }
        }
      }
    }
    return SharedCountdown(
      countdownId: json['countdownId'] as String,
      title: clampTitle(json['title'] as String? ?? ''),
      emoji: (json['emoji'] as String?)?.trim().isNotEmpty == true
          ? (json['emoji'] as String).trim()
          : defaultEmoji,
      location: clampLocation(json['location'] as String?),
      targetAtUtc: DateTime.parse(json['targetAtUtc'] as String).toUtc(),
      coverBlob: rawBlob is Map
          ? EncryptedBlobRef.fromJson(Map<String, Object?>.from(rawBlob))
          : null,
      todos: List<CountdownTodoItem>.unmodifiable(parsedTodos),
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
      authorDeviceId: json['authorDeviceId'] as String? ?? '',
      authorMemberSlot: json['authorMemberSlot'] as String?,
      seq: json['seq'] as int?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedCountdown &&
          runtimeType == other.runtimeType &&
          countdownId == other.countdownId &&
          title == other.title &&
          emoji == other.emoji &&
          location == other.location &&
          targetAtUtc.toUtc() == other.targetAtUtc.toUtc() &&
          coverBlob == other.coverBlob &&
          _listEquals(todos, other.todos) &&
          updatedAtUtc.toUtc() == other.updatedAtUtc.toUtc() &&
          authorDeviceId == other.authorDeviceId &&
          authorMemberSlot == other.authorMemberSlot &&
          seq == other.seq;

  @override
  int get hashCode => Object.hash(
    countdownId,
    title,
    emoji,
    location,
    targetAtUtc.toUtc(),
    coverBlob,
    Object.hashAll(todos),
    updatedAtUtc.toUtc(),
    authorDeviceId,
    authorMemberSlot,
    seq,
  );

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Strictly opaque on-device reminder specification (`S-01`, `S-02`, `ADR-0014`).
/// Never carries countdown titles, locations, emojis, or notes.
class CountdownReminderSpec {
  const CountdownReminderSpec({
    required this.id,
    required this.triggerAtEpochMs,
    required this.kind,
  });

  static const String kindDayBefore = 'day_before';
  static const String kindEventTime = 'event_time';

  final String id;
  final int triggerAtEpochMs;
  final String kind;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'id': id,
    'triggerAtEpochMs': triggerAtEpochMs,
    'kind': kind,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CountdownReminderSpec &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          triggerAtEpochMs == other.triggerAtEpochMs &&
          kind == other.kind;

  @override
  int get hashCode => Object.hash(id, triggerAtEpochMs, kind);
}

/// Builds the opaque on-device reminder list (1 day before + event time) for all
/// upcoming countdowns strictly in the future (`S5-APP-01`, `ADR-0014`).
List<CountdownReminderSpec> buildCountdownReminders(
  List<SharedCountdown> countdowns, {
  DateTime? nowUtc,
}) {
  final int nowMs = (nowUtc ?? DateTime.now().toUtc())
      .toUtc()
      .millisecondsSinceEpoch;
  final List<CountdownReminderSpec> specs = <CountdownReminderSpec>[];
  for (final SharedCountdown c in countdowns) {
    final DateTime target = c.targetAtUtc.toUtc();
    final int eventMs = target.millisecondsSinceEpoch;
    final int dayBeforeMs = target
        .subtract(const Duration(hours: 24))
        .millisecondsSinceEpoch;
    if (dayBeforeMs > nowMs) {
      specs.add(
        CountdownReminderSpec(
          id: '${c.countdownId}:day_before',
          triggerAtEpochMs: dayBeforeMs,
          kind: CountdownReminderSpec.kindDayBefore,
        ),
      );
    }
    if (eventMs > nowMs) {
      specs.add(
        CountdownReminderSpec(
          id: '${c.countdownId}:event_time',
          triggerAtEpochMs: eventMs,
          kind: CountdownReminderSpec.kindEventTime,
        ),
      );
    }
  }
  specs.sort(
    (CountdownReminderSpec a, CountdownReminderSpec b) =>
        a.triggerAtEpochMs.compareTo(b.triggerAtEpochMs),
  );
  return specs;
}
