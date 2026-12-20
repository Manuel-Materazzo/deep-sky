import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:deep_sky/data/blob_api_client.dart';
import 'package:deep_sky/data/encrypted_blob_service.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<LocalDeviceIdentity> createIdentity({
    required DeepSkyCrypto crypto,
    int currentKeyEpoch = 1,
    Map<int, Uint8List> epochSecrets = const <int, Uint8List>{},
  }) async {
    final SimpleKeyPair authKp = await crypto.generateDeviceAuthKeyPair();
    final SimpleKeyPair kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List recoverySeed = crypto.generateRecoverySeed();
    return LocalDeviceIdentity(
      serverUrl: 'https://blob.example.test',
      coupleId: '11111111-1111-4111-8111-111111111111',
      deviceId: '22222222-2222-4222-8222-222222222222',
      deviceLabel: 'Test Phone',
      authPrivateKeySeed: Uint8List.fromList(
        await authKp.extractPrivateKeyBytes(),
      ),
      authPublicKey: Uint8List.fromList(
        (await authKp.extractPublicKey()).bytes,
      ),
      kemPrivateKey: Uint8List.fromList(await kemKp.extractPrivateKeyBytes()),
      kemPublicKey: Uint8List.fromList((await kemKp.extractPublicKey()).bytes),
      recoverySeed: recoverySeed,
      recoverySavedConfirmed: true,
      pairingCompleted: true,
      nameSetupCompleted: true,
      currentKeyEpoch: currentKeyEpoch,
      epochSecrets: epochSecrets,
    );
  }

  test('DeepSkyCrypto encryptBlob/decryptBlob rejects wrong key, tampered AAD, and SHA-256 mismatch', () async {
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final Uint8List epochSecret = crypto.generateEpochSecret();
    final Uint8List wrongSecret = crypto.generateEpochSecret();
    final Uint8List plaintext = Uint8List.fromList(
      utf8.encode('secret-16x9-cover-jpeg-bytes'),
    );

    final encrypted = await crypto.encryptBlob(
      plaintext: plaintext,
      epochSecret: epochSecret,
      coupleId: 'couple-1',
      blobId: 'blob-1',
      keyEpoch: 1,
    );

    final Uint8List decrypted = await crypto.decryptBlob(
      ciphertextWithTag: encrypted.ciphertextWithTag,
      nonce: encrypted.nonce,
      epochSecret: epochSecret,
      coupleId: 'couple-1',
      blobId: 'blob-1',
      keyEpoch: 1,
      expectedSha256Hex: encrypted.sha256Hex,
    );
    expect(decrypted, orderedEquals(plaintext));

    // Wrong key fails authentication
    await expectLater(
      () => crypto.decryptBlob(
        ciphertextWithTag: encrypted.ciphertextWithTag,
        nonce: encrypted.nonce,
        epochSecret: wrongSecret,
        coupleId: 'couple-1',
        blobId: 'blob-1',
        keyEpoch: 1,
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );

    // Tampered AAD (different blobId or coupleId) fails authentication
    await expectLater(
      () => crypto.decryptBlob(
        ciphertextWithTag: encrypted.ciphertextWithTag,
        nonce: encrypted.nonce,
        epochSecret: epochSecret,
        coupleId: 'couple-other',
        blobId: 'blob-1',
        keyEpoch: 1,
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );

    // SHA-256 mismatch fails before decrypt
    await expectLater(
      () => crypto.decryptBlob(
        ciphertextWithTag: encrypted.ciphertextWithTag,
        nonce: encrypted.nonce,
        epochSecret: epochSecret,
        coupleId: 'couple-1',
        blobId: 'blob-1',
        keyEpoch: 1,
        expectedSha256Hex: '0' * 64,
      ),
      throwsFormatException,
    );
  });

  test('EncryptedBlobService round-trips across epoch 1 & epoch 2, caches locally, and wipes on clearLocalCache', () async {
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final Directory tempCache = await Directory.systemTemp.createTemp(
      'deep_sky_blob_test_',
    );
    addTearDown(() async {
      if (await tempCache.exists()) {
        await tempCache.delete(recursive: true);
      }
    });

    final Map<String, ({Uint8List bytes, String nonce, int epoch})> server =
        <String, ({Uint8List bytes, String nonce, int epoch})>{};
    int getCount = 0;

    final MockClient mockHttp = MockClient((http.Request req) async {
      final String blobId = req.url.pathSegments.last;
      if (req.method == 'PUT') {
        final int epoch = int.parse(req.headers['X-Blob-Key-Epoch']!);
        final String nonce = req.headers['X-Blob-Nonce']!;
        server[blobId] = (
          bytes: Uint8List.fromList(req.bodyBytes),
          nonce: nonce,
          epoch: epoch,
        );
        return http.Response(
          jsonEncode(<String, Object?>{
            'blobId': blobId,
            'keyEpoch': epoch,
            'sizeBytes': req.bodyBytes.length,
            'sha256Ciphertext': 'ignored-by-client-uses-local',
            'createdAt': DateTime.utc(2026, 11, 29).toIso8601String(),
          }),
          201,
        );
      }
      if (req.method == 'GET') {
        getCount++;
        final stored = server[blobId];
        if (stored == null) return http.Response('', 404);
        return http.Response.bytes(
          stored.bytes,
          200,
          headers: <String, String>{
            'x-blob-key-epoch': stored.epoch.toString(),
            'x-blob-nonce': stored.nonce,
          },
        );
      }
      if (req.method == 'DELETE') {
        server.remove(blobId);
        return http.Response('', 204);
      }
      return http.Response('', 405);
    });

    final BlobApiClient apiClient = BlobApiClient(
      baseUrl: 'https://blob.example.test',
      httpClient: mockHttp,
      crypto: crypto,
    );
    final EncryptedBlobService service = EncryptedBlobService(
      apiClient: apiClient,
      crypto: crypto,
      cacheDirResolver: () async => tempCache,
    );

    // 1. Upload at epoch 1
    final LocalDeviceIdentity epoch1Id = await createIdentity(
      crypto: crypto,
      currentKeyEpoch: 1,
    );
    final Uint8List img1 = Uint8List.fromList(List<int>.generate(64, (i) => i));
    final EncryptedBlobRef ref1 = await service.uploadEncryptedBlob(
      identity: epoch1Id,
      plaintext: img1,
    );
    expect(ref1.keyEpoch, 1);

    // Ensure ciphertext on server is NOT plaintext
    expect(server[ref1.blobId]!.bytes, isNot(orderedEquals(img1)));

    // 2. Rotate to epoch 2 (ADR-0012): epoch-1 blob remains readable via recoverySeed / epochSecrets[1]
    final Uint8List epoch1Root = await crypto.deriveCoupleRootKey(
      epoch1Id.recoverySeed!,
    );
    final Uint8List epoch2Secret = crypto.generateEpochSecret();
    final LocalDeviceIdentity epoch2Id = LocalDeviceIdentity(
      serverUrl: epoch1Id.serverUrl,
      coupleId: epoch1Id.coupleId,
      deviceId: epoch1Id.deviceId,
      deviceLabel: epoch1Id.deviceLabel,
      authPrivateKeySeed: epoch1Id.authPrivateKeySeed,
      authPublicKey: epoch1Id.authPublicKey,
      kemPrivateKey: epoch1Id.kemPrivateKey,
      kemPublicKey: epoch1Id.kemPublicKey,
      recoverySeed: crypto.generateRecoverySeed(),
      recoverySavedConfirmed: true,
      pairingCompleted: true,
      nameSetupCompleted: true,
      currentKeyEpoch: 2,
      epochSecrets: <int, Uint8List>{1: epoch1Root, 2: epoch2Secret},
    );

    // Wipe cache so loadDecryptedBlob must hit server and decrypt historical epoch 1 blob
    await service.clearLocalCache();
    expect(await tempCache.exists(), isFalse);

    final Uint8List loaded1 = await service.loadDecryptedBlob(
      identity: epoch2Id,
      ref: ref1,
    );
    expect(loaded1, orderedEquals(img1));
    expect(getCount, 1);

    // Second read hits memory cache (no extra GET)
    final Uint8List cached1 = await service.loadDecryptedBlob(
      identity: epoch2Id,
      ref: ref1,
    );
    expect(cached1, orderedEquals(img1));
    expect(getCount, 1);

    // Disk cache must store ciphertext (not plaintext) and be readable by a fresh service instance (R35-04)
    final List<FileSystemEntity> diskFiles = await tempCache.list().toList();
    expect(diskFiles.length, 1);
    final Uint8List onDisk = await (diskFiles.single as File).readAsBytes();
    expect(onDisk, isNot(orderedEquals(img1)));
    expect(onDisk, orderedEquals(server[ref1.blobId]!.bytes));

    final EncryptedBlobService coldService = EncryptedBlobService(
      apiClient: apiClient,
      crypto: crypto,
      cacheDirResolver: () async => tempCache,
    );
    final Uint8List coldLoaded = await coldService.loadDecryptedBlob(
      identity: epoch2Id,
      ref: ref1,
    );
    expect(coldLoaded, orderedEquals(img1));
    expect(getCount, 1);

    // 3. Upload at epoch 2 and verify round-trip
    final Uint8List img2 = Uint8List.fromList(
      List<int>.generate(96, (i) => 255 - i),
    );
    final EncryptedBlobRef ref2 = await service.uploadEncryptedBlob(
      identity: epoch2Id,
      plaintext: img2,
    );
    expect(ref2.keyEpoch, 2);
    await service.clearLocalCache();
    final Uint8List loaded2 = await service.loadDecryptedBlob(
      identity: epoch2Id,
      ref: ref2,
    );
    expect(loaded2, orderedEquals(img2));
  });
}
