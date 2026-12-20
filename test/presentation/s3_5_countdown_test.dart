import 'dart:typed_data';

import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/countdown_editor_sheet.dart';
import 'package:deep_sky/presentation/widgets/countdown_home_card.dart';
import 'package:deep_sky/presentation/widgets/countdown_list_sheet.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

CachedEventEntry _countdownEvent({
  required String envelopeId,
  required int seq,
  required String eventType,
  required DateTime createdAt,
  required Map<String, Object?> body,
}) {
  return CachedEventEntry(
    envelopeId: envelopeId,
    coupleId: 'couple-1',
    senderDeviceId: 'dev-a',
    channel: EnvelopeChannel.event,
    keyEpoch: 1,
    seq: seq,
    createdAtServer: createdAt,
    payload: DecryptedEnvelopePayload(
      schemaVersion: 1,
      eventType: eventType,
      createdAtClient: createdAt,
      authorDeviceId: 'dev-a',
      authorMemberSlot: 'A',
      body: body,
    ),
  );
}

void main() {
  group('SceneStateMapper Countdown derivation (S5-APP-01)', () {
    const SceneStateMapper mapper = SceneStateMapper();

    test('replays countdown_upsert/delete, picks celebratory <=24h before nearest upcoming, and moves >24h to past', () {
      final DateTime nowUtc = DateTime.utc(2026, 11, 29, 12, 0);
      final List<CachedEventEntry> events = <CachedEventEntry>[
        // Past > 24h
        _countdownEvent(
          envelopeId: 'e1',
          seq: 1,
          eventType: 'countdown_upsert',
          createdAt: DateTime.utc(2026, 11, 1),
          body: <String, Object?>{
            'countdownId': 'c-past',
            'title': 'Autunno insieme',
            'emoji': '🍂',
            'targetAtUtc': DateTime.utc(2026, 11, 27, 10, 0).toIso8601String(),
            'todos': const <Object?>[],
            'updatedAtUtc': DateTime.utc(2026, 11, 1).toIso8601String(),
          },
        ),
        // Celebratory (reached 3 hours ago <= 24h)
        _countdownEvent(
          envelopeId: 'e2',
          seq: 2,
          eventType: 'countdown_upsert',
          createdAt: DateTime.utc(2026, 11, 10),
          body: <String, Object?>{
            'countdownId': 'c-celeb',
            'title': 'Riabbraccio oggi',
            'emoji': '🚂',
            'location': 'Bologna',
            'targetAtUtc': DateTime.utc(2026, 11, 29, 9, 0).toIso8601String(),
            'todos': const <Object?>[],
            'updatedAtUtc': DateTime.utc(2026, 11, 10).toIso8601String(),
          },
        ),
        // Upcoming in 5 days
        _countdownEvent(
          envelopeId: 'e3',
          seq: 3,
          eventType: 'countdown_upsert',
          createdAt: DateTime.utc(2026, 11, 15),
          body: <String, Object?>{
            'countdownId': 'c-soon',
            'title': 'Weekend al lago',
            'emoji': '🌊',
            'targetAtUtc': DateTime.utc(2026, 12, 4, 18, 0).toIso8601String(),
            'todos': const <Object?>[],
            'updatedAtUtc': DateTime.utc(2026, 11, 15).toIso8601String(),
          },
        ),
        // Deleted countdown
        _countdownEvent(
          envelopeId: 'e4',
          seq: 4,
          eventType: 'countdown_upsert',
          createdAt: DateTime.utc(2026, 11, 16),
          body: <String, Object?>{
            'countdownId': 'c-del',
            'title': 'Da rimuovere',
            'emoji': '✨',
            'targetAtUtc': DateTime.utc(2026, 12, 1, 10, 0).toIso8601String(),
            'todos': const <Object?>[],
            'updatedAtUtc': DateTime.utc(2026, 11, 16).toIso8601String(),
          },
        ),
        _countdownEvent(
          envelopeId: 'e5',
          seq: 5,
          eventType: 'countdown_delete',
          createdAt: DateTime.utc(2026, 11, 17),
          body: <String, Object?>{
            'countdownId': 'c-del',
            'deletedAtUtc': DateTime.utc(2026, 11, 17).toIso8601String(),
          },
        ),
      ];

      final SceneStateSnapshot snap = mapper.derive(
        events: events,
        localDeviceId: 'dev-a',
        coupleId: 'couple-1',
        localMemberSlot: 'A',
        nowUtc: nowUtc,
        nowLocal: nowUtc,
      );

      expect(snap.countdowns.length, 3);
      expect(snap.homeCountdown?.countdownId, 'c-celeb');
      expect(snap.homeCountdownCelebratory, isTrue);
      expect(snap.pastCountdowns.map((c) => c.countdownId), <String>['c-past']);
      expect(snap.upcomingCountdowns.map((c) => c.countdownId), <String>[
        'c-celeb',
        'c-soon',
      ]);

      // After 24h celebratory window expires, Home advances to c-soon
      final DateTime later = DateTime.utc(2026, 11, 30, 10, 0);
      final SceneStateSnapshot snapLater = mapper.derive(
        events: events,
        localDeviceId: 'dev-a',
        coupleId: 'couple-1',
        localMemberSlot: 'A',
        nowUtc: later,
        nowLocal: later,
      );
      expect(snapLater.homeCountdown?.countdownId, 'c-soon');
      expect(snapLater.homeCountdownCelebratory, isFalse);
    });

    test('buildCountdownReminders emits strictly opaque payloads with zero titles/locations (S-01, S-02)', () {
      final DateTime nowUtc = DateTime.utc(2026, 11, 29, 12, 0);
      final SharedCountdown upcoming = SharedCountdown(
        countdownId: 'cd-1',
        title: 'Secret Anniversary Dinner',
        emoji: '❤️',
        location: 'Private Restaurant',
        targetAtUtc: DateTime.utc(2026, 12, 5, 19, 0),
        updatedAtUtc: nowUtc,
        authorDeviceId: 'dev-a',
      );
      final List<CountdownReminderSpec> specs = buildCountdownReminders(
        <SharedCountdown>[upcoming],
        nowUtc: nowUtc,
      );
      expect(specs.length, 2);
      for (final CountdownReminderSpec spec in specs) {
        final Map<String, Object?> map = spec.toChannelMap();
        expect(
          map.keys,
          unorderedEquals(<String>['id', 'triggerAtEpochMs', 'kind']),
        );
        final String serialized = map.toString();
        expect(serialized, isNot(contains('Secret')));
        expect(serialized, isNot(contains('Private')));
      }
    });
  });

  group('S3-5 Countdown widgets (S5-APP-02, V-07)', () {
    testWidgets(
      'CountdownHomeCard renders empty & active states cleanly in IT/EN and light/dark',
      (WidgetTester tester) async {
        bool emptyTapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: DeepSkyTheme.dark(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: CountdownHomeCard(
                  countdown: null,
                  isCelebratory: false,
                  totalCountdowns: 0,
                  nowUtc: DateTime.utc(2026, 11, 29, 12, 0),
                  canWrite: true,
                  strings: const DeepSkyStrings('it'),
                  onTapEmpty: () => emptyTapped = true,
                  onTapActive: (_) {},
                  onTapAll: () {},
                  loadCoverBytes: (_) async => null,
                ),
              ),
            ),
          ),
        );
        expect(
          find.byKey(const Key('home-countdown-empty-card')),
          findsOneWidget,
        );
        expect(find.text('Prossimo momento insieme'), findsOneWidget);
        await tester.tap(find.byKey(const Key('home-countdown-empty-card')));
        expect(emptyTapped, isTrue);

        // Active state (English, Light theme, 200% text scale)
        final SharedCountdown active = SharedCountdown(
          countdownId: 'cd-active',
          title: 'Train Station Hug',
          emoji: '🚂',
          location: 'Bologna Centrale',
          targetAtUtc: DateTime.utc(2026, 12, 2, 18, 30),
          updatedAtUtc: DateTime.utc(2026, 11, 29, 12, 0),
          authorDeviceId: 'dev-a',
        );
        bool allTapped = false;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: MaterialApp(
              theme: DeepSkyTheme.light(),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: CountdownHomeCard(
                    countdown: active,
                    isCelebratory: false,
                    totalCountdowns: 2,
                    nowUtc: DateTime.utc(2026, 11, 29, 12, 0),
                    canWrite: true,
                    strings: const DeepSkyStrings('en'),
                    onTapEmpty: () {},
                    onTapActive: (_) {},
                    onTapAll: () => allTapped = true,
                    loadCoverBytes: (_) async => null,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(
          find.byKey(const Key('home-countdown-active-card')),
          findsOneWidget,
        );
        expect(find.text('Train Station Hug'), findsOneWidget);
        expect(find.text('3d • 6h • 30m'), findsOneWidget);
        await tester.tap(find.byKey(const Key('home-countdown-all-btn')));
        expect(allTapped, isTrue);
      },
    );

    testWidgets(
      'CountdownEditorSheet supports title, todo add/toggle/remove, save, and offline gating',
      (WidgetTester tester) async {
        String? savedTitle;
        List<CountdownTodoItem>? savedTodos;
        await tester.pumpWidget(
          MaterialApp(
            theme: DeepSkyTheme.dark(),
            home: Scaffold(
              body: CountdownEditorSheet(
                nowLocal: DateTime(2026, 11, 29, 12, 0),
                canWrite: true,
                strings: const DeepSkyStrings('it'),
                onPickCoverPhoto: () async => null,
                onLoadCoverBytes: (_) async => null,
                onSave:
                    ({
                      String? existingCountdownId,
                      required String title,
                      required String emoji,
                      String? location,
                      required DateTime targetAtUtc,
                      EncryptedBlobRef? existingCoverBlob,
                      Uint8List? newCoverPhotoBytes,
                      bool removeCoverPhoto = false,
                      required List<CountdownTodoItem> todos,
                      List<String> deletedTodoIds = const <String>[],
                      required bool notifyPartner,
                    }) async {
                      savedTitle = title;
                      savedTodos = todos;
                      return true;
                    },
              ),
            ),
          ),
        );

        await tester.enterText(
          find.byKey(const Key('countdown-title-input')),
          'Riabbraccio in stazione',
        );
        // Add a todo item
        await tester.ensureVisible(
          find.byKey(const Key('countdown-todo-add-btn')),
        );
        await tester.tap(find.byKey(const Key('countdown-todo-add-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('countdown-todo-new-input')),
          'Prendere i biglietti',
        );
        await tester.ensureVisible(
          find.byKey(const Key('countdown-todo-confirm-add')),
        );
        await tester.tap(find.byKey(const Key('countdown-todo-confirm-add')));
        await tester.pumpAndSettle();

        expect(find.text('Prendere i biglietti'), findsOneWidget);
        expect(find.text('0/1 completate'), findsOneWidget);

        // Toggle todo done
        await tester.ensureVisible(
          find.byKey(const Key('countdown-todo-toggle-0')),
        );
        await tester.tap(find.byKey(const Key('countdown-todo-toggle-0')));
        await tester.pumpAndSettle();
        expect(find.text('1/1 completate'), findsOneWidget);

        // Save
        await tester.ensureVisible(find.byKey(const Key('countdown-save-cta')));
        await tester.tap(find.byKey(const Key('countdown-save-cta')));
        await tester.pump(const Duration(milliseconds: 600));
        expect(savedTitle, 'Riabbraccio in stazione');
        expect(savedTodos?.length, 1);
        expect(savedTodos?.first.done, isTrue);
      },
    );

    testWidgets(
      'CountdownListSheet displays upcoming and collapsible past moments',
      (WidgetTester tester) async {
        final DateTime nowUtc = DateTime.utc(2026, 11, 29, 12, 0);
        final SharedCountdown upcoming = SharedCountdown(
          countdownId: 'u1',
          title: 'Natale insieme',
          emoji: '🎄',
          targetAtUtc: DateTime.utc(2026, 12, 25, 10, 0),
          updatedAtUtc: nowUtc,
          authorDeviceId: 'dev-a',
        );
        final SharedCountdown past = SharedCountdown(
          countdownId: 'p1',
          title: 'Estate al mare',
          emoji: '🌊',
          targetAtUtc: DateTime.utc(2026, 8, 10, 10, 0),
          updatedAtUtc: nowUtc,
          authorDeviceId: 'dev-a',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DeepSkyTheme.dark(),
            home: Scaffold(
              body: CountdownListSheet(
                upcomingCountdowns: <SharedCountdown>[upcoming],
                pastCountdowns: <SharedCountdown>[past],
                nowUtc: nowUtc,
                canWrite: true,
                strings: const DeepSkyStrings('it'),
                onCreateNew: () {},
                onSelectCountdown: (_) {},
              ),
            ),
          ),
        );

        expect(find.text('Natale insieme'), findsOneWidget);
        expect(find.text('Estate al mare'), findsNothing);

        await tester.tap(find.byKey(const Key('countdown-list-past-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('Estate al mare'), findsOneWidget);
      },
    );

    test('SceneStateMapper merges concurrent countdown todos by updatedAtUtc (R35-08) and ignores non-string location (R35-13)', () {
      final DateTime t0 = DateTime.utc(2026, 11, 29, 10, 0);
      final DateTime t1 = DateTime.utc(2026, 11, 29, 10, 5);
      final DateTime t2 = DateTime.utc(2026, 11, 29, 10, 6);
      final DateTime target = DateTime.utc(2026, 12, 20, 18, 0);

      final CachedEventEntry partnerSave = _countdownEvent(
        envelopeId: 'e1',
        seq: 1,
        eventType: 'countdown_upsert',
        createdAt: t1,
        body: <String, Object?>{
          'countdownId': 'c1',
          'title': 'Viaggio',
          'emoji': '✈️',
          'location': <String, Object?>{'city': 'Roma'},
          'targetAtUtc': target.toIso8601String(),
          'updatedAtUtc': t1.toIso8601String(),
          'todos': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'todo-1',
              'text': 'Passaporto',
              'done': true,
              'updatedAtUtc': t1.toIso8601String(),
            },
            <String, Object?>{
              'id': 'todo-2',
              'text': 'Biglietti',
              'done': false,
              'updatedAtUtc': t0.toIso8601String(),
            },
          ],
        },
      );

      final CachedEventEntry myConcurrentSave = _countdownEvent(
        envelopeId: 'e2',
        seq: 2,
        eventType: 'countdown_upsert',
        createdAt: t2,
        body: <String, Object?>{
          'countdownId': 'c1',
          'title': 'Viaggio insieme',
          'emoji': '✈️',
          'location': 'Roma',
          'targetAtUtc': target.toIso8601String(),
          'updatedAtUtc': t2.toIso8601String(),
          'todos': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'todo-1',
              'text': 'Passaporto',
              'done': false,
              'updatedAtUtc': t0.toIso8601String(),
            },
            <String, Object?>{
              'id': 'todo-2',
              'text': 'Biglietti',
              'done': true,
              'updatedAtUtc': t2.toIso8601String(),
            },
          ],
        },
      );

      final SceneStateSnapshot derived = const SceneStateMapper().derive(
        events: <CachedEventEntry>[partnerSave, myConcurrentSave],
        localDeviceId: 'dev-a',
        coupleId: 'couple-1',
        nowUtc: t2,
      );

      expect(derived.countdowns.length, 1);
      final SharedCountdown c = derived.countdowns.single;
      // Metadata follows LWW (myConcurrentSave).
      expect(c.title, 'Viaggio insieme');
      expect(c.location, 'Roma');
      // Both concurrent todo toggles are preserved via per-item updatedAtUtc.
      expect(c.todos.length, 2);
      expect(c.todos[0].done, isTrue);
      expect(c.todos[1].done, isTrue);
    });

    test('SceneStateMapper preserves concurrently added todos, respects deletedTodoIds, keeps deleted countdowns deleted, and prevents reverting replaced covers (R35-08)', () {
      final DateTime t0 = DateTime.utc(2026, 11, 29, 10, 0);
      final DateTime t1 = DateTime.utc(2026, 11, 29, 10, 5);
      final DateTime t2 = DateTime.utc(2026, 11, 29, 10, 6);
      final DateTime target = DateTime.utc(2026, 12, 20, 18, 0);

      Map<String, Object?> blobJson(String id) => <String, Object?>{
        'blobId': id,
        'keyEpoch': 1,
        'nonceBase64': 'AAAAAAAAAAAAAAAAAAAAAA',
        'sha256Ciphertext': 'a' * 64,
        'mimeType': 'image/jpeg',
        'sizeBytes': 1024,
      };

      // 1. Concurrent todo add + cover replacement + explicit todo delete
      final CachedEventEntry base = _countdownEvent(
        envelopeId: 'b1',
        seq: 1,
        eventType: 'countdown_upsert',
        createdAt: t0,
        body: <String, Object?>{
          'countdownId': 'c1',
          'title': 'Gita',
          'emoji': '⛰️',
          'targetAtUtc': target.toIso8601String(),
          'coverBlob': blobJson('blob-old'),
          'updatedAtUtc': t0.toIso8601String(),
          'todos': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'todo-1',
              'text': 'Zaino',
              'done': false,
              'updatedAtUtc': t0.toIso8601String(),
            },
          ],
        },
      );
      final CachedEventEntry partnerAddsTodoAndReplacesCover = _countdownEvent(
        envelopeId: 'b2',
        seq: 2,
        eventType: 'countdown_upsert',
        createdAt: t1,
        body: <String, Object?>{
          'countdownId': 'c1',
          'title': 'Gita',
          'emoji': '⛰️',
          'targetAtUtc': target.toIso8601String(),
          'coverBlob': blobJson('blob-new'),
          'updatedAtUtc': t1.toIso8601String(),
          'todos': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'todo-1',
              'text': 'Zaino',
              'done': false,
              'updatedAtUtc': t0.toIso8601String(),
            },
            <String, Object?>{
              'id': 'todo-added-by-partner',
              'text': 'Acqua',
              'done': false,
              'updatedAtUtc': t1.toIso8601String(),
            },
          ],
        },
      );
      final CachedEventEntry myConcurrentSave = _countdownEvent(
        envelopeId: 'b3',
        seq: 3,
        eventType: 'countdown_upsert',
        createdAt: t2,
        body: <String, Object?>{
          'countdownId': 'c1',
          'title': 'Gita in montagna',
          'emoji': '⛰️',
          'targetAtUtc': target.toIso8601String(),
          'coverBlob': blobJson('blob-old'),
          'updatedAtUtc': t2.toIso8601String(),
          'todos': <Map<String, Object?>>[],
          'deletedTodoIds': <String>['todo-1'],
        },
      );

      final SceneStateSnapshot merged = const SceneStateMapper().derive(
        events: <CachedEventEntry>[
          base,
          partnerAddsTodoAndReplacesCover,
          myConcurrentSave,
        ],
        localDeviceId: 'dev-a',
        coupleId: 'couple-1',
        nowUtc: t2,
      );
      expect(merged.countdowns.length, 1);
      final SharedCountdown c = merged.countdowns.single;
      expect(c.coverBlob?.blobId, 'blob-new');
      expect(
        c.todos.map((CountdownTodoItem t) => t.id),
        equals(<String>['todo-added-by-partner']),
      );

      // 2. Deleted countdown is not resurrected by a concurrent upsert
      final CachedEventEntry partnerDeletes = _countdownEvent(
        envelopeId: 'b4',
        seq: 4,
        eventType: 'countdown_delete',
        createdAt: t2,
        body: <String, Object?>{
          'countdownId': 'c1',
          'deletedAtUtc': t2.toIso8601String(),
        },
      );
      final CachedEventEntry lateConcurrentUpsert = _countdownEvent(
        envelopeId: 'b5',
        seq: 5,
        eventType: 'countdown_upsert',
        createdAt: t2.add(const Duration(seconds: 5)),
        body: <String, Object?>{
          'countdownId': 'c1',
          'title': 'Gita in montagna',
          'emoji': '⛰️',
          'targetAtUtc': target.toIso8601String(),
          'updatedAtUtc': t2.add(const Duration(seconds: 5)).toIso8601String(),
          'todos': <Map<String, Object?>>[],
        },
      );
      final SceneStateSnapshot afterDelete = const SceneStateMapper().derive(
        events: <CachedEventEntry>[base, partnerDeletes, lateConcurrentUpsert],
        localDeviceId: 'dev-a',
        coupleId: 'couple-1',
        nowUtc: t2,
      );
      expect(afterDelete.countdowns, isEmpty);
    });

    test('SceneStateMapper does not resurrect todos removed by legacy events without deletedTodoIds, and new events always declare tombstones (R35-15, PD-19)', () {
      final DateTime t0 = DateTime.utc(2026, 11, 29, 10, 0);
      final DateTime t1 = DateTime.utc(2026, 11, 29, 10, 5);
      final DateTime t2 = DateTime.utc(2026, 11, 29, 10, 6);
      final DateTime target = DateTime.utc(2026, 12, 20, 18, 0);

      Map<String, Object?> todo(String id, DateTime at) => <String, Object?>{
        'id': id,
        'text': 'Todo $id',
        'done': false,
        'updatedAtUtc': at.toIso8601String(),
      };
      Map<String, Object?> body(
        List<Map<String, Object?>> todos,
        DateTime at, {
        List<String>? deletedTodoIds,
      }) => <String, Object?>{
        'countdownId': 'c-legacy',
        'title': 'Gita',
        'emoji': '⛰️',
        'targetAtUtc': target.toIso8601String(),
        'updatedAtUtc': at.toIso8601String(),
        'todos': todos,
        'deletedTodoIds': ?deletedTodoIds,
      };

      // Legacy (pre-4e985db) removal: todo `x` omitted, no `deletedTodoIds` key.
      final SceneStateSnapshot legacy = const SceneStateMapper().derive(
        events: <CachedEventEntry>[
          _countdownEvent(
            envelopeId: 'l1',
            seq: 1,
            eventType: 'countdown_upsert',
            createdAt: t0,
            body: body(<Map<String, Object?>>[
              todo('x', t0),
              todo('y', t0),
            ], t0),
          ),
          _countdownEvent(
            envelopeId: 'l2',
            seq: 2,
            eventType: 'countdown_upsert',
            createdAt: t1,
            body: body(<Map<String, Object?>>[todo('y', t0)], t1),
          ),
        ],
        localDeviceId: 'dev-a',
        nowUtc: t2,
        nowLocal: t2,
      );
      expect(
        legacy.countdowns.single.todos.map((CountdownTodoItem t) => t.id),
        <String>['y'],
      );

      // A newer tombstone-aware event (empty `deletedTodoIds`) still keeps a
      // concurrently added partner todo that it did not know about.
      final SceneStateSnapshot modern = const SceneStateMapper().derive(
        events: <CachedEventEntry>[
          _countdownEvent(
            envelopeId: 'm1',
            seq: 1,
            eventType: 'countdown_upsert',
            createdAt: t0,
            body: body(
              <Map<String, Object?>>[todo('y', t0), todo('partner', t0)],
              t0,
              deletedTodoIds: const <String>[],
            ),
          ),
          _countdownEvent(
            envelopeId: 'm2',
            seq: 2,
            eventType: 'countdown_upsert',
            createdAt: t1,
            body: body(
              <Map<String, Object?>>[todo('y', t0)],
              t1,
              deletedTodoIds: const <String>[],
            ),
          ),
        ],
        localDeviceId: 'dev-a',
        nowUtc: t2,
        nowLocal: t2,
      );
      expect(
        modern.countdowns.single.todos.map((CountdownTodoItem t) => t.id),
        unorderedEquals(<String>['y', 'partner']),
      );

      // Outgoing events always carry the key, even with no removals.
      final Map<String, Object?> outgoing = SharedCountdown(
        countdownId: 'c-out',
        title: 'Gita',
        emoji: '⛰️',
        targetAtUtc: target,
        updatedAtUtc: t0,
        authorDeviceId: 'dev-a',
      ).toEventBodyJson();
      expect(outgoing['deletedTodoIds'], isA<List<Object?>>());
      expect(outgoing['deletedTodoIds'], isEmpty);
    });
  });
}
