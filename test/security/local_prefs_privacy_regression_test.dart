import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// R34-I1 regression (`S3-SEC-01`, `S-05`, `P-07`, `ADR-0013`): device-local preferences never leave
/// the phone, upload envelopes expose only the agreed outer keys, and wakeup hints are exact.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const PlatformCapabilities caps = PlatformCapabilities(
    packageName: 'com.vectevo.deep_sky',
    androidApiLevel: 35,
    versionName: '1.3.0',
    versionCode: 4,
    supportsRequestInstallPackages: false,
  );
  const String coupleId = 'couple-r34';
  const String deviceId = 'dev-a-r34';

  test('paired sends keep quiet hours, language and update dismissal local, upload only the agreed outer keys and exact wakeup hints', () async {
    final String manifestRaw = File('content/packs/v1/manifest.json')
        .readAsStringSync();

    // Paired identity (memberSlot A) with sentinel device-local view state.
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List seed = Uint8List.fromList(
      List<int>.generate(32, (int i) => i + 41),
    );
    final Uint8List rootKey = await crypto.deriveCoupleRootKey(seed);
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: coupleId,
      deviceId: deviceId,
      deviceLabel: 'Phone A',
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
      memberSlot: 'A',
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));
    await LocalSceneViewStateStore(store).save(
      const LocalSceneViewState(
        quietHoursEnabled: true,
        quietHoursStartMinutes: 1313,
        quietHoursEndMinutes: 313,
        languageCode: 'en',
        dismissedUpdateVersionCode: 98765,
        discreetHomeWidgets: true,
        showFullDetailsOnLockScreen: false,
        lockScreenWallpaperEnabled: true,
        lockScreenBackdropMode: LockScreenBackdropMode.photo,
        lockScreenVerticalOffsetPercent: 71,
        lockScreenHorizontalOffsetPercent: 27,
        lockScreenCardShape: LockScreenCardShape.circle,
        lockScreenScalePercent: 93,
      ),
    );

    final List<String> requestDumps = <String>[];
    final List<String> requestPaths = <String>[];
    final List<Map<String, Object?>> uploads = <Map<String, Object?>>[];
    final List<Map<String, Object?>> stored = <Map<String, Object?>>[];
    final MockClient server = MockClient((http.Request req) async {
      requestPaths.add('${req.method} ${req.url.path}');
      requestDumps.add('${req.url}\n${req.headers}\n${req.body}');
      if (req.url.path == '/api/v1/system/compatibility') {
        return http.Response(
          '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': stored,
            'nextAfterSeq': stored.length,
            'hasMore': false,
            'coupleKeyEpoch': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'POST') {
        final Map<String, Object?> body =
            jsonDecode(req.body) as Map<String, Object?>;
        uploads.add(body);
        final Map<String, Object?> row = <String, Object?>{
          ...body,
          'coupleId': coupleId,
          'senderDeviceId': deviceId,
          'seq': stored.length + 1,
          'createdAtServer': DateTime.now().toUtc().toIso8601String(),
        };
        stored.add(row);
        return http.Response(jsonEncode(row), 201);
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'deviceId': deviceId,
              'label': 'Phone A',
              'enrolledVia': 'INVITE_INIT',
              'memberSlot': 'A',
              'createdAt': '2026-11-20T10:00:00Z',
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
      keyStore: store,
      httpClient: server,
      loadAssetString: (_) async => manifestRaw,
      loadCapabilities: () async => caps,
      enableSkyRefreshTimer: false,
    );
    await ctrl.initialize();
    await ctrl.sendThinkingOfYou(note: 'ciao');
    await ctrl.setMoodOfTheDay(preset: MoodPreset.cuddly);
    await ctrl.setMoodOfTheDay(customEmoji: '🦊', customLabel: 'Volpina');
    await ctrl.setQuietHours(startMinutes: 1212, endMinutes: 212);
    await ctrl.setLanguageCode('it');
    await ctrl.refreshSync();

    expect(ctrl.errorNotice, isNull);
    expect(uploads, hasLength(3));

    // 1) Nothing local ever appears in any request URL, header or body.
    const List<String> forbiddenKeys = <String>[
      'quietHours',
      'languageCode',
      'dismissedUpdateVersionCode',
      '98765',
      'discreetHomeWidgets',
      'showFullDetailsOnLockScreen',
      'lockScreenWallpaperEnabled',
      'lockScreenBackdropMode',
      'lockScreenVerticalOffsetPercent',
      'lockScreenHorizontalOffsetPercent',
      'lockScreenCardShape',
      'lockScreenScalePercent',
    ];
    expect(requestDumps, isNotEmpty);
    for (final String dump in requestDumps) {
      for (final String needle in forbiddenKeys) {
        expect(dump, isNot(contains(needle)), reason: 'leaked $needle');
      }
    }

    // 2) Exact outer upload keys and exact wakeup hints; no legacy /push/wakeup call.
    for (final Map<String, Object?> body in uploads) {
      expect(body.keys.toSet(), <String>{
        'envelopeId',
        'channel',
        'keyEpoch',
        'nonceB64',
        'ciphertextB64',
        'wakeupHint',
      });
    }
    expect(
      uploads.map((Map<String, Object?> b) => b['wakeupHint']).toList(),
      <String>[
        'wakeup.thinking_of_you',
        'wakeup.new_moment',
        'wakeup.new_moment',
      ],
    );
    expect(
      requestPaths.where((String p) => p.contains('/push/wakeup')),
      isEmpty,
    );

    // 3) Decrypt every upload with the couple key: no local pref in plaintext,
    //    correct bodies and authorship.
    final List<DecryptedEnvelopePayload> plain = <DecryptedEnvelopePayload>[];
    for (final Map<String, Object?> row in stored) {
      plain.add(
        await crypto.decryptEnvelope(
          rootKey: rootKey,
          expectedCoupleId: coupleId,
          envelope: EncryptedEnvelope.fromJson(row),
        ),
      );
    }
    expect(plain, hasLength(3));
    for (final DecryptedEnvelopePayload p in plain) {
      final String json = jsonEncode(p.toJson());
      for (final String needle in <String>[
        ...forbiddenKeys,
        '1313',
        '1212',
        'Minutes',
      ]) {
        expect(
          json,
          isNot(contains(needle)),
          reason: 'plaintext leaked $needle',
        );
      }
      expect(p.authorMemberSlot, 'A');
      expect(p.authorDeviceId, deviceId);
    }
    expect(plain[0].eventType, 'thinking_of_you');
    expect(plain[0].body, <String, Object?>{'note': 'ciao'});
    expect(plain[1].eventType, 'mood_of_the_day');
    expect(plain[1].body, <String, Object?>{
      'presetKey': MoodPreset.cuddly.wireKey,
      'emoji': MoodPreset.cuddly.emoji,
    });
    expect(plain[2].eventType, 'mood_of_the_day');
    expect(plain[2].body, <String, Object?>{
      'presetKey': MoodPreset.customWireKey,
      'emoji': '🦊',
      'customLabel': 'Volpina',
    });

    // Local state really changed (so the leak checks above are not vacuous).
    expect(ctrl.localSceneViewState.quietHoursStartMinutes, 1212);
    expect(ctrl.localSceneViewState.quietHoursEndMinutes, 212);
    expect(ctrl.localSceneViewState.languageCode, 'it');
    expect(ctrl.localSceneViewState.dismissedUpdateVersionCode, 98765);
    ctrl.dispose();
  });
}
