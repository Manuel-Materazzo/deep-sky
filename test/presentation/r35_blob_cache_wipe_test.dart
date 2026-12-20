import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/platform/native_bridge.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _StubBlobCacheNativeBridge extends NativeBridge {
  _StubBlobCacheNativeBridge(this.cacheDirPath);

  final String cacheDirPath;

  @override
  Future<String?> getBlobCacheRootDir() async => cacheDirPath;

  @override
  Future<void> clearRuntimePushConfig() async {}

  @override
  Future<void> clearCountdownReminders() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unpairCouple wipes persisted blob cache even when no cover was loaded in this session (R35-05)', () async {
    final Directory tempCache = await Directory.systemTemp.createTemp(
      'deep_sky_r35_05_',
    );
    addTearDown(() async {
      if (await tempCache.exists()) {
        await tempCache.delete(recursive: true);
      }
    });
    final File seededFile = File(
      '${tempCache.path}${Platform.pathSeparator}old_blob_abc.cache',
    );
    await seededFile.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3, 4]));
    expect(await seededFile.exists(), isTrue);

    final String manifestRaw = File('content/packs/v1/manifest.json')
        .readAsStringSync();
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-r35',
      deviceId: 'dev-a-r35',
      deviceLabel: 'Phone A',
      authPrivateKeySeed: Uint8List.fromList(
        await authKp.extractPrivateKeyBytes(),
      ),
      authPublicKey: Uint8List.fromList(
        (await authKp.extractPublicKey()).bytes,
      ),
      kemPrivateKey: Uint8List.fromList(await kemKp.extractPrivateKeyBytes()),
      kemPublicKey: Uint8List.fromList((await kemKp.extractPublicKey()).bytes),
      recoverySeed: crypto.generateRecoverySeed(),
      pairingCompleted: true,
      nameSetupCompleted: true,
      recoverySavedConfirmed: true,
      memberSlot: 'A',
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));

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
      if (req.url.path == '/api/v1/pairing/couple' && req.method == 'DELETE') {
        return http.Response('', 204);
      }
      return http.Response('{}', 200);
    });

    final DeepSkyController ctrl = DeepSkyController(
      keyStore: store,
      httpClient: server,
      nativeBridge: _StubBlobCacheNativeBridge(tempCache.path),
      loadAssetString: (_) async => manifestRaw,
      loadCapabilities: () async => const PlatformCapabilities(
        packageName: 'com.vectevo.deep_sky',
        androidApiLevel: 35,
        versionName: '1.3.0',
        versionCode: 4,
        supportsRequestInstallPackages: false,
      ),
      enableSkyRefreshTimer: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    // Unpair without ever loading or uploading a cover photo in this session.
    await ctrl.unpairCouple();

    expect(await seededFile.exists(), isFalse);
    expect(await tempCache.exists(), isFalse);
  });

  test('upsertCountdown deletes newly uploaded blob if sendEncryptedEvent fails (R35-12)', () async {
    final String manifestRaw = File('content/packs/v1/manifest.json')
        .readAsStringSync();
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-r35-12',
      deviceId: 'dev-a-r35-12',
      deviceLabel: 'Phone A',
      authPrivateKeySeed: Uint8List.fromList(
        await authKp.extractPrivateKeyBytes(),
      ),
      authPublicKey: Uint8List.fromList(
        (await authKp.extractPublicKey()).bytes,
      ),
      kemPrivateKey: Uint8List.fromList(await kemKp.extractPrivateKeyBytes()),
      kemPublicKey: Uint8List.fromList((await kemKp.extractPublicKey()).bytes),
      recoverySeed: crypto.generateRecoverySeed(),
      pairingCompleted: true,
      nameSetupCompleted: true,
      recoverySavedConfirmed: true,
      memberSlot: 'A',
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));

    String? uploadedBlobId;
    final List<String> deletedBlobIds = <String>[];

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
      if (req.url.path.startsWith('/api/v1/blobs/') && req.method == 'PUT') {
        uploadedBlobId = req.url.pathSegments.last;
        return http.Response(
          jsonEncode(<String, Object?>{
            'blobId': uploadedBlobId,
            'keyEpoch': 1,
            'sizeBytes': req.bodyBytes.length,
            'sha256Ciphertext': 'a' * 64,
            'createdAt': DateTime.utc(2026, 11, 30).toIso8601String(),
          }),
          201,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'POST') {
        return http.Response('{"message":"transient failure"}', 500);
      }
      if (req.url.path.startsWith('/api/v1/blobs/') && req.method == 'DELETE') {
        deletedBlobIds.add(req.url.pathSegments.last);
        return http.Response('', 204);
      }
      return http.Response('{}', 200);
    });

    final DeepSkyController ctrl = DeepSkyController(
      keyStore: store,
      httpClient: server,
      nativeBridge: _StubBlobCacheNativeBridge(''),
      loadAssetString: (_) async => manifestRaw,
      loadCapabilities: () async => const PlatformCapabilities(
        packageName: 'com.vectevo.deep_sky',
        androidApiLevel: 35,
        versionName: '1.3.0',
        versionCode: 4,
        supportsRequestInstallPackages: false,
      ),
      enableSkyRefreshTimer: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    await ctrl.upsertCountdown(
      title: 'Test Moment',
      emoji: '✨',
      targetAtUtc: DateTime.utc(2026, 12, 25, 10, 0),
      newCoverPhotoBytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
    );

    expect(uploadedBlobId, isNotNull);
    expect(deletedBlobIds, equals(<String>[uploadedBlobId!]));
    expect(ctrl.errorNotice, isNotNull);
  });
}
