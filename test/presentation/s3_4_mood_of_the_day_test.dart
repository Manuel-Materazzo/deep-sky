import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/scene_manifest_parser.dart';
import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/presentation/deep_sky_app.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/mood_composer_sheet.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:deep_sky/scene/hybrid_scene_canvas.dart';
import 'package:deep_sky/scene/scene_manifest.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final String v1ManifestRaw = File('content/packs/v1/manifest.json')
      .readAsStringSync();

  const PlatformCapabilities testCaps = PlatformCapabilities(
    packageName: 'com.vectevo.deep_sky',
    androidApiLevel: 35,
    versionName: '1.3.0',
    versionCode: 4,
    supportsRequestInstallPackages: false,
  );

  Future<({InMemorySecureKeyStore store, Uint8List rootKey})> buildPairedStore({
    String deviceId = 'dev-a-1',
    String deviceLabel = 'Marco',
    String? memberSlot = 'A',
    List<CachedEventEntry> cachedEvents = const <CachedEventEntry>[],
  }) async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List seed = Uint8List.fromList(
      List<int>.generate(32, (int i) => i + 23),
    );
    final Uint8List rootKey = await crypto.deriveCoupleRootKey(seed);
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-s34',
      deviceId: deviceId,
      deviceLabel: deviceLabel,
      authPrivateKeySeed: Uint8List.fromList(
        await authKp.extractPrivateKeyBytes(),
      ),
      authPublicKey: Uint8List.fromList(
        (await authKp.extractPublicKey()).bytes,
      ),
      kemPrivateKey: Uint8List.fromList(await kemKp.extractPrivateKeyBytes()),
      kemPublicKey: Uint8List.fromList((await kemKp.extractPublicKey()).bytes),
      recoverySeed: seed,
      pairingCompleted: true,
      nameSetupCompleted: true,
      recoverySavedConfirmed: true,
      memberSlot: memberSlot,
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));
    if (cachedEvents.isNotEmpty) {
      await EncryptedLocalCache(keyStore: store).saveEvents(
        coupleRootKey: rootKey,
        coupleId: id.coupleId,
        entries: cachedEvents,
      );
    }
    return (store: store, rootKey: rootKey);
  }

  CachedEventEntry moodEntry({
    required String envelopeId,
    required int seq,
    required String authorDeviceId,
    required String? authorMemberSlot,
    required DateTime createdAtUtc,
    required String presetKey,
    required String emoji,
    String? customLabel,
  }) {
    return CachedEventEntry(
      envelopeId: envelopeId,
      coupleId: 'couple-s34',
      senderDeviceId: authorDeviceId,
      channel: EnvelopeChannel.event,
      keyEpoch: 1,
      seq: seq,
      createdAtServer: createdAtUtc,
      payload: DecryptedEnvelopePayload(
        schemaVersion: 1,
        eventType: 'mood_of_the_day',
        createdAtClient: createdAtUtc,
        authorDeviceId: authorDeviceId,
        authorMemberSlot: authorMemberSlot,
        body: <String, Object?>{
          'presetKey': presetKey,
          'emoji': emoji,
          'customLabel': ?customLabel,
        },
      ),
    );
  }

  test('MoodPreset labels are gender-neutral IT/EN, custom cap is 12 chars, and SharedMoodArtifact round-trips JSON', () {
    expect(MoodPreset.values, hasLength(6));
    for (final MoodPreset preset in MoodPreset.values) {
      expect(MoodPreset.fromWireKey(preset.wireKey), preset);
      expect(preset.localizedLabel('it'), isNotEmpty);
      expect(preset.localizedLabel('en'), isNotEmpty);
      expect(preset.localizedSubtitle('it'), isNotEmpty);
      expect(preset.localizedSubtitle('en'), isNotEmpty);
    }
    expect(MoodPreset.peaceful.localizedLabel('it'), 'In pace');
    expect(MoodPreset.cuddly.localizedLabel('it'), 'Voglia di coccole');
    expect(MoodPreset.lowEnergy.localizedLabel('it'), 'Senza energie');
    expect(MoodPreset.reflective.localizedLabel('it'), 'Tra i pensieri');
    expect(MoodPreset.radiant.localizedLabel('it'), 'Luce dentro');
    expect(MoodPreset.fragile.localizedLabel('it'), "Un po' fragile");

    expect(
      MoodPreset.clampCustomLabel('  Sognante e felice!  '),
      'Sognante e f',
    );
    expect(MoodPreset.clampCustomLabel('  Felice 🌸✨  '), 'Felice');
    expect(MoodPreset.clampCustomLabel('   '), '');

    final SharedMoodArtifact artifact = SharedMoodArtifact(
      envelopeId: 'env-1',
      seq: 4,
      authorDeviceId: 'dev-a',
      authorMemberSlot: 'A',
      createdAtUtc: DateTime.utc(2026, 11, 28, 12, 30),
      presetKey: MoodPreset.customWireKey,
      emoji: '☕',
      customLabel: 'Caffè lento',
    );
    final SharedMoodArtifact decoded = SharedMoodArtifact.fromJson(
      artifact.toJson(),
    );
    expect(decoded, artifact);
    expect(decoded.isCustom, isTrue);
    expect(decoded.resolvedLabel('it'), 'Caffè lento');
    expect(decoded.resolvedLabel('en'), 'Caffè lento');
  });

  test('SceneStateMapper derives latest same-day mood per slot, preserves IR-02 authorship, prefers partner for room accent, and rolls over at local midnight', () {
    const SceneStateMapper mapper = SceneStateMapper();
    final DateTime todayMorningUtc = DateTime(2026, 11, 28, 9, 0).toUtc();
    final DateTime todayAfternoonUtc = DateTime(2026, 11, 28, 15, 0).toUtc();
    final DateTime yesterdayUtc = DateTime(2026, 11, 27, 22, 0).toUtc();

    final List<CachedEventEntry> events = <CachedEventEntry>[
      moodEntry(
        envelopeId: 'env-yesterday',
        seq: 1,
        authorDeviceId: 'dev-b-old',
        authorMemberSlot: 'B',
        createdAtUtc: yesterdayUtc,
        presetKey: MoodPreset.lowEnergy.wireKey,
        emoji: MoodPreset.lowEnergy.emoji,
      ),
      moodEntry(
        envelopeId: 'env-me-1',
        seq: 2,
        authorDeviceId: 'dev-a-old-phone',
        authorMemberSlot: 'A',
        createdAtUtc: todayMorningUtc,
        presetKey: MoodPreset.reflective.wireKey,
        emoji: MoodPreset.reflective.emoji,
      ),
      moodEntry(
        envelopeId: 'env-me-2',
        seq: 3,
        authorDeviceId: 'dev-a-new-phone',
        authorMemberSlot: 'A',
        createdAtUtc: todayAfternoonUtc,
        presetKey: MoodPreset.radiant.wireKey,
        emoji: MoodPreset.radiant.emoji,
      ),
      moodEntry(
        envelopeId: 'env-partner-1',
        seq: 4,
        authorDeviceId: 'dev-b-replaced',
        authorMemberSlot: 'B',
        createdAtUtc: todayMorningUtc,
        presetKey: MoodPreset.peaceful.wireKey,
        emoji: MoodPreset.peaceful.emoji,
      ),
    ];

    final SceneStateSnapshot today = mapper.derive(
      events: events,
      localDeviceId: 'dev-a-new-phone',
      coupleId: 'couple-s34',
      localMemberSlot: 'A',
      nowUtc: todayAfternoonUtc,
      nowLocal: DateTime(2026, 11, 28, 18, 0),
    );
    expect(today.myTodayMood?.preset, MoodPreset.radiant);
    expect(today.partnerTodayMood?.preset, MoodPreset.peaceful);
    expect(today.activeRoomMood?.preset, MoodPreset.peaceful);
    expect(today.floorLampLit, isFalse);
    expect(
      today.sharedSnapshot?.todayMoods.keys,
      containsAll(<String>['A', 'B']),
    );

    // Midnight rollover on next local calendar day resets today's mood while preserving events
    final SceneStateSnapshot nextDay = mapper.derive(
      events: events,
      localDeviceId: 'dev-a-new-phone',
      coupleId: 'couple-s34',
      localMemberSlot: 'A',
      nowUtc: DateTime(2026, 11, 29, 0, 5).toUtc(),
      nowLocal: DateTime(2026, 11, 29, 0, 5),
    );
    expect(nextDay.myTodayMood, isNull);
    expect(nextDay.partnerTodayMood, isNull);
    expect(nextDay.activeRoomMood, isNull);
    expect(nextDay.sharedSnapshot?.todayMoods, isEmpty);
  });

  test('DeepSkyController.setMoodOfTheDay sends E2EE mood_of_the_day with wakeup.new_moment, caps custom label to 12 chars, and notifies on midnight rollover', () async {
    DateTime currentUtc = DateTime(2026, 11, 28, 22, 30).toUtc();
    DateTime currentLocal = DateTime(2026, 11, 28, 23, 30);
    final List<Map<String, Object?>> uploadedEnvelopes =
        <Map<String, Object?>>[];
    int legacyPushCalls = 0;

    final paired = await buildPairedStore();
    final MockClient server = MockClient((http.Request req) async {
      if (req.url.path == '/api/v1/system/compatibility') {
        return http.Response(
          '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': uploadedEnvelopes,
            'nextAfterSeq': uploadedEnvelopes.length,
            'hasMore': false,
            'coupleKeyEpoch': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'POST') {
        final Map<String, Object?> body =
            jsonDecode(req.body) as Map<String, Object?>;
        final Map<String, Object?> stored = <String, Object?>{
          ...body,
          'coupleId': 'couple-s34',
          'senderDeviceId': 'dev-a-1',
          'seq': uploadedEnvelopes.length + 1,
          'createdAtServer': currentUtc.toIso8601String(),
        };
        uploadedEnvelopes.add(stored);
        return http.Response(jsonEncode(stored), 201);
      }
      if (req.url.path == '/api/v1/push/wakeup') {
        legacyPushCalls++;
        return http.Response('{}', 200);
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'deviceId': 'dev-a-1',
              'label': 'Marco',
              'enrolledVia': 'INVITE_INIT',
              'memberSlot': 'A',
              'createdAt': '2026-11-20T10:00:00Z',
              'revokedAt': null,
            },
            <String, Object?>{
              'deviceId': 'dev-b-1',
              'label': 'Anna',
              'enrolledVia': 'INVITE_JOIN',
              'memberSlot': 'B',
              'createdAt': '2026-11-20T10:05:00Z',
              'revokedAt': null,
            },
          ]),
          200,
        );
      }
      if (req.url.path == '/api/v1/push/config') {
        return http.Response('{"enabled":false}', 200);
      }
      return http.Response('{}', 404);
    });

    final DeepSkyController ctrl = DeepSkyController(
      keyStore: paired.store,
      httpClient: server,
      loadAssetString: (_) async => v1ManifestRaw,
      loadCapabilities: () async => testCaps,
      enableSkyRefreshTimer: false,
      clockUtc: () => currentUtc,
      clockLocal: () => currentLocal,
    );
    await ctrl.initialize();

    await ctrl.setMoodOfTheDay(preset: MoodPreset.cuddly);
    expect(ctrl.errorNotice, isNull);
    expect(uploadedEnvelopes, hasLength(1));
    expect(uploadedEnvelopes.single['wakeupHint'], 'wakeup.new_moment');
    expect(legacyPushCalls, 0);
    // R34-I1: base64 ciphertext can never contain the plaintext, so verify by decrypting.
    final DecryptedEnvelopePayload firstPlain = await DeepSkyCrypto()
        .decryptEnvelope(
          rootKey: paired.rootKey,
          expectedCoupleId: 'couple-s34',
          envelope: EncryptedEnvelope.fromJson(uploadedEnvelopes.single),
        );
    expect(firstPlain.eventType, 'mood_of_the_day');
    expect(firstPlain.authorMemberSlot, 'A');
    expect(firstPlain.body, <String, Object?>{
      'presetKey': MoodPreset.cuddly.wireKey,
      'emoji': MoodPreset.cuddly.emoji,
    });
    expect(uploadedEnvelopes.single.containsKey('presetKey'), isFalse);
    expect(uploadedEnvelopes.single.containsKey('emoji'), isFalse);
    expect(ctrl.sceneState.myTodayMood?.preset, MoodPreset.cuddly);

    // Update mood on the same local day with custom emoji + >12-char label
    await ctrl.setMoodOfTheDay(
      customEmoji: '☕',
      customLabel: 'TroppoAssonnato',
    );
    expect(uploadedEnvelopes, hasLength(2));
    expect(uploadedEnvelopes.last['wakeupHint'], 'wakeup.new_moment');
    expect(ctrl.sceneState.myTodayMood?.isCustom, isTrue);
    expect(ctrl.sceneState.myTodayMood?.emoji, '☕');
    expect(ctrl.sceneState.myTodayMood?.customLabel, 'TroppoAssonn');
    expect(ctrl.sceneState.myTodayMood?.customLabel?.runes.length, 12);

    // Advance past midnight (staying in SkyPeriod.night) -> refreshLocalSkyPeriod notifies and clears mood
    int notifications = 0;
    ctrl.addListener(() => notifications++);
    currentUtc = DateTime(2026, 11, 29, 0, 5).toUtc();
    currentLocal = DateTime(2026, 11, 29, 0, 5);
    ctrl.refreshLocalSkyPeriod();
    expect(notifications, 1);
    expect(ctrl.sceneState.myTodayMood, isNull);
    expect(ctrl.sceneState.activeRoomMood, isNull);
    expect(ctrl.events, hasLength(2));
  });

  test('R34-03: SceneStateMapper normalizes received mood emoji to one grapheme, falls back to the preset emoji, and drops unusable moods', () {
    const SceneStateMapper mapper = SceneStateMapper();
    final DateTime nowUtc = DateTime(2026, 11, 28, 12, 0).toUtc();
    final DateTime nowLocal = DateTime(2026, 11, 28, 13, 0);

    SceneStateSnapshot derive(List<CachedEventEntry> events) => mapper.derive(
      events: events,
      localDeviceId: 'dev-a-1',
      coupleId: 'couple-s34',
      localMemberSlot: 'A',
      nowUtc: nowUtc,
      nowLocal: nowLocal,
    );

    CachedEventEntry partner(String presetKey, Object? emoji, {String? label}) {
      final CachedEventEntry base = moodEntry(
        envelopeId: 'env-$presetKey',
        seq: 1,
        authorDeviceId: 'dev-b-1',
        authorMemberSlot: 'B',
        createdAtUtc: nowUtc,
        presetKey: presetKey,
        emoji: '',
        customLabel: label,
      );
      return CachedEventEntry(
        envelopeId: base.envelopeId,
        coupleId: base.coupleId,
        senderDeviceId: base.senderDeviceId,
        channel: base.channel,
        keyEpoch: base.keyEpoch,
        seq: base.seq,
        createdAtServer: base.createdAtServer,
        payload: DecryptedEnvelopePayload(
          schemaVersion: 1,
          eventType: 'mood_of_the_day',
          createdAtClient: nowUtc,
          authorDeviceId: 'dev-b-1',
          authorMemberSlot: 'B',
          body: <String, Object?>{
            'presetKey': presetKey,
            'emoji': ?emoji,
            'customLabel': ?label,
          },
        ),
      );
    }

    // Valid cases are unchanged.
    final SceneStateSnapshot valid = derive(<CachedEventEntry>[
      partner(MoodPreset.cuddly.wireKey, MoodPreset.cuddly.emoji),
    ]);
    expect(valid.partnerTodayMood?.emoji, MoodPreset.cuddly.emoji);
    final SceneStateSnapshot validCustom = derive(<CachedEventEntry>[
      partner(MoodPreset.customWireKey, '🦊', label: 'Volpina'),
    ]);
    expect(validCustom.partnerTodayMood?.emoji, '🦊');
    expect(validCustom.partnerTodayMood?.customLabel, 'Volpina');

    // A 260-character emoji string collapses to one grapheme.
    final SceneStateSnapshot longEmoji = derive(<CachedEventEntry>[
      partner(MoodPreset.customWireKey, '🦊' * 130, label: 'Volpina'),
    ]);
    expect(longEmoji.partnerTodayMood?.emoji, '🦊');

    // Multi-emoji string keeps the first grapheme only.
    final SceneStateSnapshot multi = derive(<CachedEventEntry>[
      partner(MoodPreset.customWireKey, '🦊☕🌙', label: 'Volpina'),
    ]);
    expect(multi.partnerTodayMood?.emoji, '🦊');

    // Preset with a junk emoji falls back to the preset emoji.
    final SceneStateSnapshot junkPreset = derive(<CachedEventEntry>[
      partner(MoodPreset.cuddly.wireKey, 'x' * 260),
    ]);
    expect(junkPreset.partnerTodayMood?.preset, MoodPreset.cuddly);
    expect(junkPreset.partnerTodayMood?.emoji, MoodPreset.cuddly.emoji);

    // Custom mood with no valid emoji and no preset fallback is dropped.
    expect(
      derive(<CachedEventEntry>[
        partner(MoodPreset.customWireKey, 'x' * 260, label: 'Volpina'),
      ]).partnerTodayMood,
      isNull,
    );
    expect(
      derive(<CachedEventEntry>[
        partner(MoodPreset.customWireKey, null, label: 'Volpina'),
      ]).partnerTodayMood,
      isNull,
    );
  });

  testWidgets(
    'Home Mood Bar renders all 4 states, 200% text scale without overflow, MoodComposerSheet flow, and couch ambient accent with reduceMotion fallback',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final DateTime nowUtc = DateTime(2026, 11, 28, 19, 0).toUtc();
      final DateTime nowLocal = DateTime(2026, 11, 28, 20, 0);
      final List<Map<String, Object?>> uploadedEnvelopes =
          <Map<String, Object?>>[];
      bool simulateOffline = false;

      final paired = await buildPairedStore();
      final MockClient server = MockClient((http.Request req) async {
        if (simulateOffline) {
          throw const SocketException('Offline');
        }
        if (req.url.path == '/api/v1/system/compatibility') {
          return http.Response(
            '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
            200,
          );
        }
        if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'items': uploadedEnvelopes,
              'nextAfterSeq': uploadedEnvelopes.length,
              'hasMore': false,
              'coupleKeyEpoch': 1,
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'POST') {
          final Map<String, Object?> body =
              jsonDecode(req.body) as Map<String, Object?>;
          final Map<String, Object?> stored = <String, Object?>{
            ...body,
            'coupleId': 'couple-s34',
            'senderDeviceId': 'dev-a-1',
            'seq': uploadedEnvelopes.length + 1,
            'createdAtServer': nowUtc.toIso8601String(),
          };
          uploadedEnvelopes.add(stored);
          return http.Response(jsonEncode(stored), 201);
        }
        if (req.url.path == '/api/v1/pairing/devices') {
          return http.Response(
            jsonEncode(<Map<String, Object?>>[
              <String, Object?>{
                'deviceId': 'dev-a-1',
                'label': 'Marco',
                'enrolledVia': 'INVITE_INIT',
                'memberSlot': 'A',
                'createdAt': '2026-11-20T10:00:00Z',
                'revokedAt': null,
              },
              <String, Object?>{
                'deviceId': 'dev-b-1',
                'label': 'Anna',
                'enrolledVia': 'INVITE_JOIN',
                'memberSlot': 'B',
                'createdAt': '2026-11-20T10:05:00Z',
                'revokedAt': null,
              },
            ]),
            200,
          );
        }
        if (req.url.path == '/api/v1/push/config') {
          return http.Response('{"enabled":false}', 200);
        }
        return http.Response('{}', 404);
      });

      final DeepSkyController ctrl = DeepSkyController(
        keyStore: paired.store,
        httpClient: server,
        loadAssetString: (_) async => v1ManifestRaw,
        loadCapabilities: () async => testCaps,
        enableSkyRefreshTimer: false,
        clockUtc: () => nowUtc,
        clockLocal: () => nowLocal,
      );
      ctrl.reduceMotion = false;

      final ValueNotifier<double> textScale = ValueNotifier<double>(1.0);
      addTearDown(textScale.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<double>(
          valueListenable: textScale,
          builder: (BuildContext context, double scale, Widget? child) {
            return MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: child!,
            );
          },
          child: DeepSkyApp(controller: ctrl),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();

      // State 1: Neither partner has set today's mood -> no aura, no drifting emojis, lamp calm
      expect(find.byKey(const Key('home-mood-bar')), findsOneWidget);
      expect(find.text('Come ti senti oggi?'), findsOneWidget);
      expect(find.text('Tocca per scegliere'), findsOneWidget);
      expect(find.byKey(const Key('mood-couch-aura')), findsNothing);
      expect(find.byKey(const Key('mood-drifting-emojis')), findsNothing);
      expect(ctrl.sceneState.floorLampLit, isFalse);

      // Open sheet -> partner echo card absent when partner hasn't set mood; Skip closes without uploading
      await tester.tap(find.byKey(const Key('home-mood-bar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mood-composer-sheet')), findsOneWidget);
      expect(find.byKey(const Key('mood-partner-echo-card')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('mood-skip-button')));
      await tester.tap(find.byKey(const Key('mood-skip-button')));
      await tester.pumpAndSettle();
      expect(uploadedEnvelopes, isEmpty);

      // Re-open sheet -> switch to Custom mood, pick ☕, enter 12 chars, and Save
      await tester.tap(find.byKey(const Key('home-mood-bar')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('mood-custom-emoji-button')),
      );
      await tester.tap(find.byKey(const Key('mood-custom-emoji-button')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('mood-emoji-option-2')),
      ); // ☕
      await tester.tap(find.byKey(const Key('mood-emoji-option-2')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('mood-custom-input')),
        'Sognante1234',
      );
      await tester.pump();
      expect(find.text('12/12'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('mood-save-button')));
      await tester.tap(find.byKey(const Key('mood-save-button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      // State 3: Only me set -> Mood Bar shows Today/Oggi + aura + drifting emojis active
      expect(uploadedEnvelopes, hasLength(1));
      expect(find.textContaining('Sognante1234'), findsOneWidget);
      expect(find.text('Tocca per aggiornare'), findsOneWidget);
      expect(find.byKey(const Key('mood-couch-aura')), findsOneWidget);
      expect(find.byKey(const Key('mood-drifting-emojis')), findsOneWidget);
      expect(ctrl.sceneState.floorLampLit, isFalse);

      // With reduceMotion = true, drifting emojis stop immediately while static aura stays
      ctrl.toggleReduceMotion();
      await tester.pump();
      expect(find.byKey(const Key('mood-couch-aura')), findsOneWidget);
      expect(find.byKey(const Key('mood-drifting-emojis')), findsNothing);

      // State 2: Only partner set
      ctrl.events = <CachedEventEntry>[
        moodEntry(
          envelopeId: 'env-partner-only',
          seq: 10,
          authorDeviceId: 'dev-b-1',
          authorMemberSlot: 'B',
          createdAtUtc: nowUtc.subtract(const Duration(hours: 2)),
          presetKey: MoodPreset.peaceful.wireKey,
          emoji: MoodPreset.peaceful.emoji,
        ),
      ];
      ctrl.refreshLocalSkyPeriod();
      await tester.pump();
      expect(find.textContaining('In pace 🌸'), findsOneWidget);
      expect(find.text('Tocca per il tuo'), findsOneWidget);

      // State 4: Both set -> Home Mood Bar shows both partner & self
      ctrl.events = <CachedEventEntry>[
        ...ctrl.events,
        moodEntry(
          envelopeId: 'env-me-both',
          seq: 11,
          authorDeviceId: 'dev-a-1',
          authorMemberSlot: 'A',
          createdAtUtc: nowUtc.subtract(const Duration(minutes: 15)),
          presetKey: MoodPreset.radiant.wireKey,
          emoji: MoodPreset.radiant.emoji,
        ),
      ];
      ctrl.refreshLocalSkyPeriod();
      await tester.pump();
      expect(find.textContaining('In pace 🌸'), findsOneWidget);
      expect(find.textContaining('Luce dentro ✨'), findsOneWidget);

      // EN language & 200% text scale render without overflow
      await ctrl.setLanguageCode('en');
      textScale.value = 2.0;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Peaceful 🌸'), findsOneWidget);
      expect(find.textContaining('Radiant ✨'), findsOneWidget);

      // Restore 1.0 text scale and verify Partner echo card inside MoodComposerSheet (no note field)
      textScale.value = 1.0;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-mood-bar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mood-partner-echo-card')), findsOneWidget);
      expect(find.text('Anna today: Peaceful 🌸'), findsOneWidget);
      expect(find.text('2h ago'), findsOneWidget);
      await tester.tap(find.byKey(const Key('close-mood-composer-button')));
      await tester.pumpAndSettle();

      // Offline read-only gating (`N-03`)
      simulateOffline = true;
      await ctrl.refreshSync();
      await tester.pump();
      await tester.tap(find.byKey(const Key('home-mood-bar')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('mood-composer-offline-hint')),
        findsOneWidget,
      );
      final FilledButton saveBtn = tester.widget<FilledButton>(
        find.byKey(const Key('mood-save-button')),
      );
      expect(saveBtn.onPressed, isNull);
    },
  );

  testWidgets('MoodComposerSheet renders in light theme without exceptions', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final DateTime nowUtc = DateTime.utc(2026, 11, 28, 12, 0);
    await tester.pumpWidget(
      MaterialApp(
        theme: DeepSkyTheme.light(),
        home: Scaffold(
          body: MoodComposerSheet(
            myTodayMood: null,
            partnerTodayMood: SharedMoodArtifact(
              envelopeId: 'env-light-partner',
              authorDeviceId: 'dev-b',
              createdAtUtc: nowUtc.subtract(const Duration(minutes: 45)),
              presetKey: MoodPreset.fragile.wireKey,
              emoji: MoodPreset.fragile.emoji,
            ),
            partnerName: 'Anna',
            nowUtc: nowUtc,
            canWrite: true,
            reduceMotion: true,
            strings: const DeepSkyStrings('it'),
            onSave: ({preset, customEmoji, customLabel}) async => true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('mood-composer-sheet')), findsOneWidget);
    expect(find.text("Anna oggi: Un po' fragile 🍃"), findsOneWidget);
  });

  test('MoodEmojiUtils detects standard/ZWJ/flag/keycap emojis, preserves Italian text, and formats inputs cleanly', () {
    expect(MoodEmojiUtils.isEmojiGrapheme('🌸'), isTrue);
    expect(MoodEmojiUtils.isEmojiGrapheme('🦊'), isTrue);
    expect(MoodEmojiUtils.isEmojiGrapheme('❤️‍🔥'), isTrue);
    expect(MoodEmojiUtils.isEmojiGrapheme('🇮🇹'), isTrue);
    expect(MoodEmojiUtils.isEmojiGrapheme('1️⃣'), isTrue);
    expect(MoodEmojiUtils.isEmojiGrapheme('a'), isFalse);
    expect(MoodEmojiUtils.isEmojiGrapheme('è'), isFalse);
    expect(MoodEmojiUtils.isEmojiGrapheme('À'), isFalse);
    expect(MoodEmojiUtils.isEmojiGrapheme('5'), isFalse);
    expect(MoodEmojiUtils.isEmojiGrapheme(' '), isFalse);
    expect(MoodEmojiUtils.isEmojiGrapheme("'"), isFalse);

    expect(
      MoodEmojiUtils.stripEmojis('Caffè, àèéìòù - 24h! 🌸❤️‍🔥🇮🇹1️⃣'),
      'Caffè, àèéìòù - 24h! ',
    );

    const NoEmojiTextInputFormatter noEmoji = NoEmojiTextInputFormatter();
    final TextEditingValue strippedEdit = noEmoji.formatEditUpdate(
      const TextEditingValue(text: 'Felice '),
      const TextEditingValue(
        text: 'Felice 🌸✨',
        selection: TextSelection.collapsed(offset: 10),
      ),
    );
    expect(strippedEdit.text, 'Felice ');

    const SingleEmojiTextInputFormatter singleEmoji =
        SingleEmojiTextInputFormatter();
    final TextEditingValue replaced = singleEmoji.formatEditUpdate(
      const TextEditingValue(text: '✨'),
      const TextEditingValue(text: '✨🦊'),
    );
    expect(replaced.text, '🦊');

    final TextEditingValue rejectedText = singleEmoji.formatEditUpdate(
      const TextEditingValue(text: '✨'),
      const TextEditingValue(text: '✨abc'),
    );
    expect(rejectedText.text, '✨');
  });

  testWidgets(
    'MoodComposerSheet accepts any keyboard emoji in emoji box, strips emojis from description, and supports quick-pick chips',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? savedEmoji;
      String? savedLabel;

      await tester.pumpWidget(
        MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: Scaffold(
            body: MoodComposerSheet(
              myTodayMood: null,
              partnerTodayMood: null,
              partnerName: 'Anna',
              nowUtc: DateTime.utc(2026, 11, 29, 0, 10),
              canWrite: true,
              reduceMotion: true,
              strings: const DeepSkyStrings('it'),
              onSave: ({preset, customEmoji, customLabel}) async {
                savedEmoji = customEmoji;
                savedLabel = customLabel;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter arbitrary Unicode emoji not in quick-pick list (🦊)
      await tester.enterText(
        find.byKey(const Key('mood-custom-emoji-input')),
        '✨🦊',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('mood-custom-emoji-input')))
            .controller
            ?.text,
        '🦊',
      );

      // Typing emojis in custom description strips them while preserving plain text
      await tester.enterText(
        find.byKey(const Key('mood-custom-input')),
        'Felice 🌸✨',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('mood-custom-input')))
            .controller
            ?.text,
        'Felice ',
      );
      expect(find.text('7/12'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('mood-save-button')));
      await tester.tap(find.byKey(const Key('mood-save-button')));
      await tester.pumpAndSettle();
      expect(savedEmoji, '🦊');
      expect(savedLabel, 'Felice ');
    },
  );

  testWidgets(
    'HybridSceneCanvas renders both partners smaller randomized drifting emojis, animates across wrap-around, and respects reduceMotion',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final SceneManifest manifest = const SceneManifestParser().parseJson(
        v1ManifestRaw,
      );
      final DateTime nowUtc = DateTime.utc(2026, 11, 29, 0, 10);
      final List<SharedMoodArtifact> bothMoods = <SharedMoodArtifact>[
        SharedMoodArtifact(
          envelopeId: 'env-p',
          authorDeviceId: 'dev-b',
          authorMemberSlot: 'B',
          createdAtUtc: nowUtc.subtract(const Duration(minutes: 20)),
          presetKey: MoodPreset.peaceful.wireKey,
          emoji: MoodPreset.peaceful.emoji,
        ),
        SharedMoodArtifact(
          envelopeId: 'env-m',
          authorDeviceId: 'dev-a',
          authorMemberSlot: 'A',
          createdAtUtc: nowUtc.subtract(const Duration(minutes: 5)),
          presetKey: MoodPreset.radiant.wireKey,
          emoji: MoodPreset.radiant.emoji,
        ),
      ];

      bool reduceMotion = false;
      late StateSetter outerSetState;
      await tester.pumpWidget(
        MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                outerSetState = setState;
                return SizedBox(
                  width: 390,
                  child: HybridSceneCanvas(
                    manifest: manifest,
                    packAssetRoot: 'content/packs/v1',
                    isNight: true,
                    reduceMotion: reduceMotion,
                    moodRandomSeed: 42,
                    activeMoods: bothMoods,
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      final Finder particleContainer = find.byKey(
        const Key('mood-drifting-emojis'),
      );
      expect(find.byKey(const Key('mood-couch-aura')), findsOneWidget);
      expect(particleContainer, findsOneWidget);

      final Iterable<Text> particleTexts = tester.widgetList<Text>(
        find.descendant(of: particleContainer, matching: find.byType(Text)),
      );
      final Set<String> renderedEmojis = particleTexts
          .map((Text t) => t.data ?? '')
          .toSet();
      expect(renderedEmojis, containsAll(<String>['🌸', '✨']));
      for (final Text t in particleTexts) {
        expect(t.style?.fontSize, lessThanOrEqualTo(22.0));
      }

      // Advance across full 9s cycle + wrap-arounds cleanly without exceptions
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);

      // reduceMotion hides drifting particles while preserving dual-tint aura
      outerSetState(() => reduceMotion = true);
      await tester.pump();
      expect(find.byKey(const Key('mood-couch-aura')), findsOneWidget);
      expect(find.byKey(const Key('mood-drifting-emojis')), findsNothing);
    },
  );
}
