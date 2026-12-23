import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/platform/native_bridge.dart';
import 'package:deep_sky/presentation/deep_sky_app.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingS33NativeBridge extends NativeBridge {
  final List<({bool enabled, int startMinutes, int endMinutes})>
  quietHoursCalls = <({bool enabled, int startMinutes, int endMinutes})>[];
  final List<String> languageCalls = <String>[];
  void Function(String route)? _tapListener;
  String? pendingNotificationRoute;

  @override
  void setNotificationTapListener(void Function(String route)? listener) {
    _tapListener = listener;
  }

  @override
  Future<String?> consumePendingNotificationRoute() async {
    final String? r = pendingNotificationRoute;
    pendingNotificationRoute = null;
    return r;
  }

  void simulateNotificationTap(String route) {
    _tapListener?.call(route);
  }

  @override
  Future<void> setQuietHours({
    required bool enabled,
    required int startMinutes,
    required int endMinutes,
  }) async {
    quietHoursCalls.add((
      enabled: enabled,
      startMinutes: startMinutes,
      endMinutes: endMinutes,
    ));
  }

  @override
  Future<void> setNotificationLanguage(String languageCode) async {
    languageCalls.add(languageCode);
  }

  @override
  Future<bool> isConnectionUnmetered() async => false;

  @override
  Future<String?> getOfflineCacheRootDir() async => null;

  @override
  Future<String?> getContentPackRootDir() async => null;

  @override
  Future<NativePushStatus> getPushStatus() async => const NativePushStatus(
    configured: false,
    firebaseInitialized: false,
    projectId: '',
    appId: '',
    lastKnownToken: '',
    pendingToken: '',
    lastWakeupKey: '',
    lastWakeupEpochMs: 0,
    receivedCount: 0,
    hasNotificationPermission: false,
  );

  @override
  Future<String?> consumePendingPushToken() async => null;

  @override
  Future<void> setSecureScreen(bool enabled) async {}
}

void main() {
  final String v1ManifestRaw = File('content/packs/v1/manifest.json')
      .readAsStringSync();

  const PlatformCapabilities testCaps = PlatformCapabilities(
    packageName: 'com.vectevo.deep_sky',
    androidApiLevel: 35,
    versionName: '1.2.0',
    versionCode: 3,
    supportsRequestInstallPackages: false,
  );

  Future<InMemorySecureKeyStore> buildPairedStore({
    String deviceId = 'dev-a-1',
    String deviceLabel = 'Marco',
    String? memberSlot = 'A',
    bool nameSetupCompleted = true,
    List<CachedEventEntry> cachedEvents = const <CachedEventEntry>[],
    LocalSceneViewState? viewState,
  }) async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List seed = Uint8List.fromList(
      List<int>.generate(32, (int i) => i + 17),
    );
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-s33',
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
      nameSetupCompleted: nameSetupCompleted,
      recoverySavedConfirmed: true,
      memberSlot: memberSlot,
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));
    if (viewState != null) {
      await LocalSceneViewStateStore(store).save(viewState);
    }
    if (cachedEvents.isNotEmpty) {
      final Uint8List rootKey = await crypto.deriveCoupleRootKey(seed);
      await EncryptedLocalCache(keyStore: store).saveEvents(
        coupleRootKey: rootKey,
        coupleId: id.coupleId,
        entries: cachedEvents,
      );
    }
    return store;
  }

  testWidgets(
    'Lamp tap opens ThoughtComposerSheet (calm, reply <6h, offline), plays 3-phase animation (skipped on reduceMotion), triggers heartbeat haptic, and sends single-push wakeupHint',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final DateTime nowUtc = DateTime.utc(2026, 11, 28, 20, 0);
      final List<Map<String, Object?>> uploadedEnvelopes =
          <Map<String, Object?>>[];
      int legacyPushWakeupCalls = 0;
      bool simulateOffline = false;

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
            'coupleId': 'couple-s33',
            'senderDeviceId': 'dev-a-1',
            'seq': uploadedEnvelopes.length + 1,
            'createdAtServer': nowUtc.toIso8601String(),
          };
          uploadedEnvelopes.add(stored);
          return http.Response(jsonEncode(stored), 201);
        }
        if (req.url.path == '/api/v1/push/wakeup') {
          legacyPushWakeupCalls++;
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
        return http.Response('not found', 404);
      });

      int hapticCount = 0;
      final DeepSkyController ctrl = DeepSkyController(
        keyStore: await buildPairedStore(),
        httpClient: server,
        loadAssetString: (_) async => v1ManifestRaw,
        loadCapabilities: () async => testCaps,
        enableSkyRefreshTimer: false,
        clockUtc: () => nowUtc,
        clockLocal: () => DateTime(2026, 11, 28, 21, 0),
        onHeartbeatHaptic: () async {
          hapticCount++;
        },
      );
      // Enable animations to verify the 3-phase light animation plays on send.
      ctrl.reduceMotion = false;

      await tester.pumpWidget(DeepSkyApp(controller: ctrl));
      await tester.pumpAndSettle();

      final Finder lampSlot = find.byKey(const Key('scene-slot-floor_lamp'));
      await tester.ensureVisible(lampSlot);
      await tester.tap(lampSlot);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thought-composer-sheet')), findsOneWidget);
      expect(find.text('Lascia una piccola luce accesa'), findsOneWidget);

      // Tap one-tap prompt pill to populate text field, then send
      await tester.tap(find.byKey(const Key('thought-prompt-0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-send-thought-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Single-push CA-15: wakeupHint sent on envelope, ZERO legacy /push/wakeup calls
      expect(uploadedEnvelopes, hasLength(1));
      expect(uploadedEnvelopes.single['wakeupHint'], 'wakeup.thinking_of_you');
      expect(legacyPushWakeupCalls, 0);
      expect(hapticCount, 1);

      // 3-phase sending-the-light overlay is active mid-flight!
      expect(
        find.byKey(const Key('sending-light-animation-overlay')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('sending-light-animation-overlay')),
        findsNothing,
      );

      // With reduceMotion = true, animation overlay never plays
      ctrl.reduceMotion = true;
      await tester.tap(lampSlot);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer-send-thought-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const Key('sending-light-animation-overlay')),
        findsNothing,
      );
      await tester.pumpAndSettle();

      // Unseen <6h partner thought pre-contexts the sheet as a reply
      ctrl.events = <CachedEventEntry>[
        ...ctrl.events,
        CachedEventEntry(
          envelopeId: 'env-partner-reply',
          coupleId: 'couple-s33',
          senderDeviceId: 'dev-b-1',
          channel: EnvelopeChannel.event,
          keyEpoch: 1,
          seq: 99,
          createdAtServer: nowUtc.subtract(const Duration(minutes: 10)),
          payload: DecryptedEnvelopePayload(
            schemaVersion: 1,
            eventType: 'thinking_of_you',
            createdAtClient: nowUtc.subtract(const Duration(minutes: 10)),
            authorDeviceId: 'dev-b-1',
            authorMemberSlot: 'B',
            body: const <String, Object?>{'note': 'Buonanotte'},
          ),
        ),
      ];
      ctrl.refreshLocalSkyPeriod();
      await tester.pumpAndSettle();

      await tester.tap(lampSlot);
      await tester.pumpAndSettle();
      expect(find.text('Rimanda la luce a Anna'), findsOneWidget);
      expect(find.textContaining('Buonanotte'), findsOneWidget);
      await tester.tap(find.byKey(const Key('close-thought-composer-button')));
      await tester.pumpAndSettle();

      // Offline disables send button with calm hint inside sheet
      simulateOffline = true;
      await ctrl.refreshSync();
      await tester.pumpAndSettle();
      await tester.tap(lampSlot);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('thought-composer-offline-hint')),
        findsOneWidget,
      );
      final FilledButton offlineBtn = tester.widget<FilledButton>(
        find.byKey(const Key('composer-send-thought-button')),
      );
      expect(offlineBtn.onPressed, isNull);
    },
  );

  testWidgets(
    'ThoughtHistorySheet collapses >=2 consecutive mixed-author silent thoughts within same date group, preserves isolated single silent thoughts & date boundaries, and renders at 200% text scale',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final DateTime nowLocal = DateTime(2026, 11, 28, 21, 0);
      CachedEventEntry mkThought(
        String id,
        int seq,
        DateTime localTime, {
        required String devId,
        required String slot,
        String? note,
      }) {
        return CachedEventEntry(
          envelopeId: id,
          coupleId: 'couple-s33',
          senderDeviceId: devId,
          channel: EnvelopeChannel.event,
          keyEpoch: 1,
          seq: seq,
          createdAtServer: localTime.toUtc(),
          payload: DecryptedEnvelopePayload(
            schemaVersion: 1,
            eventType: 'thinking_of_you',
            createdAtClient: localTime.toUtc(),
            authorDeviceId: devId,
            authorMemberSlot: slot,
            body: note == null
                ? const <String, Object?>{}
                : <String, Object?>{'note': note},
          ),
        );
      }

      // Today:
      // - 20:15 noted ("Mi manchi")
      // - 14:40, 14:15, 13:45 silent (3 consecutive mixed A/B -> collapsed card "3 pensieri silenziosi scambiati", 13:45..14:40, > 6h before 21:00)
      // - 13:20 noted ("Vorrei un abbraccio")
      // - 12:05 single silent (1 isolated -> individual card with "Pensiero silenzioso")
      // Yesterday:
      // - 23:50, 22:10 silent (separate date group -> collapsed card "2 pensieri silenziosi scambiati")
      final List<CachedEventEntry> sample = <CachedEventEntry>[
        mkThought(
          't1',
          1,
          DateTime(2026, 11, 27, 22, 10),
          devId: 'dev-b-1',
          slot: 'B',
        ),
        mkThought(
          't2',
          2,
          DateTime(2026, 11, 27, 23, 50),
          devId: 'dev-a-1',
          slot: 'A',
        ),
        mkThought(
          't3',
          3,
          DateTime(2026, 11, 28, 12, 5),
          devId: 'dev-a-old',
          slot: 'A',
        ),
        mkThought(
          't4',
          4,
          DateTime(2026, 11, 28, 13, 20),
          devId: 'dev-a-1',
          slot: 'A',
          note: 'Vorrei un abbraccio',
        ),
        mkThought(
          't5',
          5,
          DateTime(2026, 11, 28, 13, 45),
          devId: 'dev-a-1',
          slot: 'A',
        ),
        mkThought(
          't6',
          6,
          DateTime(2026, 11, 28, 14, 15),
          devId: 'dev-b-1',
          slot: 'B',
        ),
        mkThought(
          't7',
          7,
          DateTime(2026, 11, 28, 14, 40),
          devId: 'dev-a-old',
          slot: 'A',
        ),
        mkThought(
          't8',
          8,
          DateTime(2026, 11, 28, 20, 15),
          devId: 'dev-a-1',
          slot: 'A',
          note: 'Mi manchi',
        ),
      ];

      final InMemorySecureKeyStore store = await buildPairedStore(
        cachedEvents: sample,
      );
      final DeepSkyController ctrl = DeepSkyController(
        keyStore: store,
        httpClient: MockClient((_) async => throw const SocketException('off')),
        loadAssetString: (_) async => v1ManifestRaw,
        loadCapabilities: () async => testCaps,
        enableSkyRefreshTimer: false,
        clockUtc: () => nowLocal.toUtc(),
        clockLocal: () => nowLocal,
      );
      ctrl.reduceMotion = true;

      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(DeepSkyApp(controller: ctrl));
      await tester.pumpAndSettle();

      // Replaced-phone attribution (IR-02): dev-a-old has memberSlot 'A' so it does NOT light lamp!
      expect(ctrl.sceneState.floorLampLit, isFalse);

      await tester.tap(find.byKey(const Key('open-thought-history-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('thought-history-sheet')), findsOneWidget);
      expect(find.textContaining('8 pensieri'), findsOneWidget);
      expect(find.text('cronologia gesti'), findsOneWidget);

      final Finder scroll = find
          .descendant(
            of: find.byKey(const Key('thought-history-list')),
            matching: find.byType(Scrollable),
          )
          .first;

      // Collapsed 3-thought run in Today with time range 13:45..14:40 and badge
      await tester.scrollUntilVisible(
        find.byKey(const Key('collapsed-silent-thoughts-card-3')),
        160,
        scrollable: scroll,
      );
      expect(
        find.byKey(const Key('collapsed-silent-thoughts-card-3')),
        findsOneWidget,
      );
      expect(find.text('3 pensieri silenziosi scambiati'), findsOneWidget);
      expect(
        find.text('tra le 13:45 e le 14:40 · tocchi di lampada'),
        findsOneWidget,
      );
      expect(find.text('3 tocchi di luce ✨'), findsOneWidget);

      // Isolated single silent thought from dev-a-old attributed to Tu (Marco)
      await tester.scrollUntilVisible(
        find.text('Pensiero silenzioso'),
        160,
        scrollable: scroll,
      );
      expect(find.text('Pensiero silenzioso'), findsOneWidget);
      expect(find.text('Luce accesa senza parole'), findsOneWidget);

      // Yesterday's 2 silent thoughts remain in Yesterday's group
      await tester.scrollUntilVisible(
        find.byKey(const Key('collapsed-silent-thoughts-card-2')),
        160,
        scrollable: scroll,
      );
      expect(
        find.byKey(const Key('collapsed-silent-thoughts-card-2')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('Quiet hours overnight wraparound and OS locale default + persistence behave accurately', () async {
    const LocalSceneViewState overnight = LocalSceneViewState(
      quietHoursEnabled: true,
      quietHoursStartMinutes: 22 * 60 + 30,
      quietHoursEndMinutes: 7 * 60 + 30,
    );
    expect(
      overnight.isQuietHoursActiveAt(DateTime(2026, 11, 28, 22, 29)),
      isFalse,
    );
    expect(
      overnight.isQuietHoursActiveAt(DateTime(2026, 11, 28, 22, 30)),
      isTrue,
    );
    expect(
      overnight.isQuietHoursActiveAt(DateTime(2026, 11, 29, 6, 45)),
      isTrue,
    );
    expect(
      overnight.isQuietHoursActiveAt(DateTime(2026, 11, 29, 7, 30)),
      isFalse,
    );
    expect(
      overnight.isQuietHoursActiveAt(DateTime(2026, 11, 29, 14, 0)),
      isFalse,
    );

    expect(
      DeepSkyController.resolveSupportedLanguageCode(const Locale('it')),
      'it',
    );
    expect(
      DeepSkyController.resolveSupportedLanguageCode(const Locale('en')),
      'en',
    );
    expect(
      DeepSkyController.resolveSupportedLanguageCode(const Locale('fr')),
      'en',
    );

    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final _RecordingS33NativeBridge bridge = _RecordingS33NativeBridge();
    final DeepSkyController ctrlFr = DeepSkyController(
      keyStore: store,
      nativeBridge: bridge,
      httpClient: MockClient((_) async => throw const SocketException('off')),
      systemLocaleResolver: () => const Locale('fr'),
      enableSkyRefreshTimer: false,
    );
    await ctrlFr.initialize();
    expect(ctrlFr.languageCode, 'en');
    expect(bridge.languageCalls, contains('en'));

    // Explicit user choice persists across restart even if OS locale is Italian
    await ctrlFr.setLanguageCode('en');
    final DeepSkyController ctrlItHost = DeepSkyController(
      keyStore: store,
      nativeBridge: bridge,
      httpClient: MockClient((_) async => throw const SocketException('off')),
      systemLocaleResolver: () => const Locale('it'),
      enableSkyRefreshTimer: false,
    );
    await ctrlItHost.initialize();
    expect(ctrlItHost.languageCode, 'en');
    ctrlFr.dispose();
    ctrlItHost.dispose();
  });

  testWidgets(
    'Quiet hours UI, notification tap -> Home routing, IR-02 enrollment/recovery slot UI, and calm Home update banner work end-to-end',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final Ed25519 ed = Ed25519();
      final SimpleKeyPair updateKp = await ed.newKeyPair();
      final SimplePublicKey updatePub = await updateKp.extractPublicKey();
      final String updatePubB64 = base64Encode(updatePub.bytes);

      final String manifestV4 = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'packId': 'com.vectevo.deep_sky',
        'packageId': 'com.vectevo.deep_sky',
        'versionCode': 4,
        'versionName': '1.3.0',
        'apkFile': 'deep-sky-1.3.0.apk',
        'apkSha256': List<String>.filled(64, 'a').join(),
        'apkSizeBytes': 12345678,
        'createdAt': '2026-11-28T18:00:00Z',
      });
      final Signature sigV4 = await ed.sign(
        utf8.encode(manifestV4),
        keyPair: updateKp,
      );
      final String sigV4B64 = base64Encode(sigV4.bytes);

      String? capturedTargetSlot;
      String? capturedPatchedSlot;
      const String updateSourceChannel = 'stable';

      final MockClient server = MockClient((http.Request req) async {
        if (req.url.host == 'api.github.com') {
          return http.Response(
            jsonEncode(<Map<String, Object?>>[
              <String, Object?>{'draft': false, 'tag_name': 'v1.3.0-preview'},
            ]),
            200,
          );
        }
        if (req.url.host == 'github.com' &&
            req.url.path.endsWith('/manifest.json')) {
          if (req.url.path.contains('/releases/latest/download/') &&
              updateSourceChannel == 'stable') {
            return http.Response('not found', 404);
          }
          return http.Response(manifestV4, 200);
        }
        if (req.url.host == 'github.com' &&
            req.url.path.endsWith('/manifest.json.sig')) {
          return http.Response(sigV4B64, 200);
        }
        if (req.url.path == '/api/v1/system/compatibility') {
          return http.Response(
            '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
            200,
          );
        }
        if (req.url.path == '/api/v1/sync/envelopes') {
          return http.Response(
            '{"items":[],"nextAfterSeq":0,"hasMore":false,"coupleKeyEpoch":1}',
            200,
          );
        }
        if (req.url.path == '/api/v1/pairing/devices' && req.method == 'GET') {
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
        if (req.url.path == '/api/v1/pairing/enrollment-invites') {
          final Map<String, Object?> body = req.body.isEmpty
              ? <String, Object?>{}
              : jsonDecode(req.body) as Map<String, Object?>;
          capturedTargetSlot = body['targetMemberSlot'] as String?;
          return http.Response(
            jsonEncode(<String, Object?>{
              'coupleId': 'couple-s33',
              'deviceId': 'dev-a-1',
              'inviteToken': 'enroll-tok-s33',
              'expiresAt': '2026-11-29T00:00:00Z',
              'memberSlot': capturedTargetSlot ?? 'A',
            }),
            201,
          );
        }
        if (req.url.path == '/api/v1/pairing/devices/me' &&
            req.method == 'PATCH') {
          final Map<String, Object?> body =
              jsonDecode(req.body) as Map<String, Object?>;
          capturedPatchedSlot = body['memberSlot'] as String?;
          return http.Response(
            jsonEncode(<String, Object?>{
              'deviceId': 'dev-rec',
              'label': body['deviceLabel'] ?? 'Anna',
              'enrolledVia': 'RECOVERY_KEY',
              'memberSlot': capturedPatchedSlot,
              'createdAt': '2026-11-28T20:00:00Z',
              'revokedAt': null,
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/push/config') {
          return http.Response('{"enabled":false}', 200);
        }
        return http.Response('not found', 404);
      });

      final _RecordingS33NativeBridge bridge = _RecordingS33NativeBridge();
      final InMemorySecureKeyStore store = await buildPairedStore();
      final DeepSkyController ctrl = DeepSkyController(
        keyStore: store,
        nativeBridge: bridge,
        httpClient: server,
        loadAssetString: (_) async => v1ManifestRaw,
        loadCapabilities: () async => testCaps,
        trustedUpdatePublicKeyB64: updatePubB64,
        enableSkyRefreshTimer: false,
      );
      ctrl.reduceMotion = true;

      await ctrl.initialize();
      await tester.pumpWidget(
        DeepSkyApp(controller: ctrl, autoInitialize: false),
      );
      await tester.pumpAndSettle();

      // Stable ignores preview-only release -> no banner
      expect(find.byKey(const Key('home-update-banner')), findsNothing);

      // Preview finds v1.3.0 (versionCode 4 > 3) -> shows calm Home update banner directly above Ti penso
      await ctrl.setUpdateChannel(UpdateChannel.preview);
      await ctrl.checkForUpdatesInBackground();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-update-banner')), findsOneWidget);

      // Dismiss hides until a higher versionCode
      await tester.tap(
        find.byKey(const Key('dismiss-home-update-banner-button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-update-banner')), findsNothing);
      expect(ctrl.localSceneViewState.dismissedUpdateVersionCode, 4);

      // Navigate to Settings -> Notifications -> toggle Quiet Hours -> verify native bridge called
      await tester.tap(find.byKey(const Key('open-settings-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-page')), findsOneWidget);

      final Finder notifSection = find.byKey(
        const Key('settings-section-notifications'),
      );
      await tester.ensureVisible(notifSection);
      await tester.pumpAndSettle();
      await tester.tap(notifSection);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-notifications-page')),
        findsOneWidget,
      );

      final Finder qhSwitch = find.byKey(const Key('quiet-hours-switch'));
      final Finder notifScroll = find
          .descendant(
            of: find.byKey(const Key('settings-notifications-page')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(qhSwitch, 200, scrollable: notifScroll);
      await tester.ensureVisible(qhSwitch);
      await tester.pumpAndSettle();
      await tester.tap(qhSwitch);
      await tester.pumpAndSettle();
      expect(ctrl.localSceneViewState.quietHoursEnabled, isTrue);
      expect(bridge.quietHoursCalls.last.enabled, isTrue);

      // Tapping an Android notification while deep in Settings pops all the way back to Home!
      bridge.simulateNotificationTap('home');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-notifications-page')),
        findsNothing,
      );
      expect(find.byKey(const Key('settings-page')), findsNothing);
      expect(find.byKey(const Key('home-shell-page')), findsOneWidget);

      // Switch to Us tab -> select partner phone for enrollment invite -> sends targetMemberSlot 'B'
      await tester.tap(find.text('Noi'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('enrollment-target-partner')));
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('create-enrollment-invite-button')),
      );
      await tester.pumpAndSettle();
      expect(capturedTargetSlot, 'B');

      // Post-recovery SpaceSetupPage prompts "Which one of you is this phone?"
      final InMemorySecureKeyStore recStore = await buildPairedStore(
        deviceId: 'dev-rec',
        deviceLabel: 'Telefono principale',
        memberSlot: null,
        nameSetupCompleted: false,
      );
      final DeepSkyController recCtrl = DeepSkyController(
        keyStore: recStore,
        nativeBridge: bridge,
        httpClient: server,
        loadAssetString: (_) async => v1ManifestRaw,
        loadCapabilities: () async => testCaps,
        enableSkyRefreshTimer: false,
      );
      recCtrl.reduceMotion = true;

      await recCtrl.initialize();
      await tester.pumpWidget(
        DeepSkyApp(
          key: const ValueKey<String>('rec-app'),
          controller: recCtrl,
          autoInitialize: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('space-setup-page')), findsOneWidget);
      expect(
        find.byKey(const Key('space-setup-member-slot-card')),
        findsOneWidget,
      );

      await tester.ensureVisible(find.byKey(const Key('space-setup-slot-B')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('space-setup-slot-B')));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('space-setup-submit-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('space-setup-submit-button')));
      await tester.pumpAndSettle();

      expect(capturedPatchedSlot, 'B');
      expect(recCtrl.identity?.memberSlot, 'B');
      expect(find.byKey(const Key('home-shell-page')), findsOneWidget);
    },
  );
}
