import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// R34-I3: forced silent syncs (notification tap, foreground push) keep a short minimum interval.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('syncOnResumeSilently keeps a 3 s floor even when forced, and a 10 s floor otherwise', () async {
    final String manifestRaw = File('content/packs/v1/manifest.json')
        .readAsStringSync();
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List seed = Uint8List.fromList(
      List<int>.generate(32, (int i) => i + 7),
    );
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-i3',
      deviceId: 'dev-a-i3',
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

    int envelopeGets = 0;
    DateTime nowUtc = DateTime.utc(2026, 11, 29, 10, 0, 0);
    final MockClient server = MockClient((http.Request req) async {
      if (req.url.path == '/api/v1/system/compatibility') {
        return http.Response(
          '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
        envelopeGets++;
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': <Object?>[],
            'nextAfterSeq': 0,
            'hasMore': false,
            'coupleKeyEpoch': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 404);
    });

    final DeepSkyController ctrl = DeepSkyController(
      keyStore: store,
      httpClient: server,
      loadAssetString: (_) async => manifestRaw,
      loadCapabilities: () async => const PlatformCapabilities(
        packageName: 'com.vectevo.deep_sky',
        androidApiLevel: 35,
        versionName: '1.3.0',
        versionCode: 4,
        supportsRequestInstallPackages: false,
      ),
      enableSkyRefreshTimer: false,
      clockUtc: () => nowUtc,
    );
    await ctrl.initialize();

    await ctrl.syncOnResumeSilently(force: true);
    final int afterFirst = envelopeGets;
    expect(afterFirst, greaterThan(0));

    // Immediate forced repeat (e.g. hostile intent loop) is ignored.
    nowUtc = nowUtc.add(const Duration(seconds: 1));
    await ctrl.syncOnResumeSilently(force: true);
    expect(envelopeGets, afterFirst);

    // Forced sync is allowed again after the 3 s floor, but a non-forced one still waits 10 s.
    nowUtc = nowUtc.add(const Duration(seconds: 3));
    await ctrl.syncOnResumeSilently();
    expect(envelopeGets, afterFirst);
    await ctrl.syncOnResumeSilently(force: true);
    expect(envelopeGets, greaterThan(afterFirst));
    final int afterSecond = envelopeGets;

    nowUtc = nowUtc.add(const Duration(seconds: 11));
    await ctrl.syncOnResumeSilently();
    expect(envelopeGets, greaterThan(afterSecond));
    ctrl.dispose();
  });
}
