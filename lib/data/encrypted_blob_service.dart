import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/blob_api_client.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';

/// Client-side E2EE binary blob encryption, upload, download, and bounded app-private
/// cache (`S5-APP-01`, `S-01`, `AD-06`, `AD-07`, `G5-06`, `ADR-0012`, `ADR-0014`).
class EncryptedBlobService {
  EncryptedBlobService({
    required this.apiClient,
    DeepSkyCrypto? crypto,
    this.cacheDirResolver,
    this.maxCacheBytes = 32 * 1024 * 1024,
  }) : _crypto = crypto ?? DeepSkyCrypto();

  final BlobApiClient apiClient;
  final DeepSkyCrypto _crypto;
  final Future<Directory?> Function()? cacheDirResolver;
  final int maxCacheBytes;

  final Map<String, Uint8List> _memoryCache = <String, Uint8List>{};
  int _memoryCacheBytes = 0;

  /// Encrypts [plaintext] under the couple's current epoch key (`HKDF-SHA256` `"deep-sky:blob:v1"`),
  /// uploads ciphertext to `/api/v1/blobs/{blobId}`, caches ciphertext on disk and plaintext in
  /// memory (`AD-06`), and returns the [EncryptedBlobRef] to embed inside an E2EE event.
  Future<EncryptedBlobRef> uploadEncryptedBlob({
    required LocalDeviceIdentity identity,
    required Uint8List plaintext,
    String mimeType = 'image/jpeg',
  }) async {
    final int keyEpoch = identity.currentKeyEpoch < 1
        ? 1
        : identity.currentKeyEpoch;
    final Uint8List epochSecret = await _resolveEpochSecret(identity, keyEpoch);
    final String blobId = _crypto.generateUuidV4();
    final ({Uint8List ciphertextWithTag, Uint8List nonce, String sha256Hex})
    encrypted = await _crypto.encryptBlob(
      plaintext: plaintext,
      epochSecret: epochSecret,
      coupleId: identity.coupleId,
      blobId: blobId,
      keyEpoch: keyEpoch,
    );
    final String nonceB64 = base64UrlEncode(encrypted.nonce)
        .replaceAll('=', '');

    await apiClient.putBlob(
      identity: identity,
      blobId: blobId,
      keyEpoch: keyEpoch,
      nonceBase64: nonceB64,
      ciphertext: encrypted.ciphertextWithTag,
    );

    final EncryptedBlobRef ref = EncryptedBlobRef(
      blobId: blobId,
      keyEpoch: keyEpoch,
      nonceBase64: nonceB64,
      sha256Ciphertext: encrypted.sha256Hex,
      mimeType: mimeType,
      sizeBytes: encrypted.ciphertextWithTag.length,
    );
    await _putInCache(
      ref,
      plaintext: plaintext,
      ciphertext: encrypted.ciphertextWithTag,
    );
    return ref;
  }

  /// Loads and decrypts a referenced E2EE blob, using bounded local ciphertext cache first and
  /// supporting historical key epochs after revocation (`ADR-0012`, `AD-06`).
  Future<Uint8List> loadDecryptedBlob({
    required LocalDeviceIdentity identity,
    required EncryptedBlobRef ref,
  }) async {
    final Uint8List? cached = await _getFromCache(identity, ref);
    if (cached != null) {
      return cached;
    }

    final BlobDownloadResponse? downloaded = await apiClient.getBlob(
      identity: identity,
      blobId: ref.blobId,
    );
    if (downloaded == null) {
      throw StateError('Blob ${ref.blobId} returned empty/304 without cache.');
    }

    final Uint8List plaintext = await _decryptWithRef(
      identity: identity,
      ref: ref,
      ciphertextWithTag: downloaded.ciphertext,
    );
    await _putInCache(
      ref,
      plaintext: plaintext,
      ciphertext: downloaded.ciphertext,
    );
    return plaintext;
  }

  Future<Uint8List> _decryptWithRef({
    required LocalDeviceIdentity identity,
    required EncryptedBlobRef ref,
    required Uint8List ciphertextWithTag,
  }) async {
    final Uint8List epochSecret = await _resolveEpochSecret(
      identity,
      ref.keyEpoch,
    );
    final Uint8List nonce = Uint8List.fromList(
      base64Url.decode(base64Url.normalize(ref.nonceBase64.trim())),
    );
    return _crypto.decryptBlob(
      ciphertextWithTag: ciphertextWithTag,
      nonce: nonce,
      epochSecret: epochSecret,
      coupleId: identity.coupleId,
      blobId: ref.blobId,
      keyEpoch: ref.keyEpoch,
      expectedSha256Hex: ref.sha256Ciphertext,
    );
  }

  Future<void> deleteBlob({
    required LocalDeviceIdentity identity,
    required String blobId,
  }) async {
    await apiClient.deleteBlob(identity: identity, blobId: blobId);
    _removeFromMemoryByBlobId(blobId);
    await _removeFromDiskByBlobId(blobId);
  }

  /// Clears all cached decrypted blobs (called on unpair / device revocation, `AD-06`, `G5-06`).
  Future<void> clearLocalCache() async {
    _memoryCache.clear();
    _memoryCacheBytes = 0;
    final Directory? dir = await _resolveCacheDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cache wipe.
      }
    }
  }

  Future<Uint8List> _resolveEpochSecret(
    LocalDeviceIdentity identity,
    int keyEpoch,
  ) async {
    final Uint8List? direct = identity.epochSecrets[keyEpoch];
    if (direct != null && direct.length == 32) {
      return direct;
    }
    if (keyEpoch == 1) {
      final Uint8List? seed = identity.recoverySeed;
      if (seed != null && seed.length == 32) {
        return _crypto.deriveCoupleRootKey(seed);
      }
    }
    throw StateError(
      'Missing epoch secret for keyEpoch=$keyEpoch on this device.',
    );
  }

  static String _cacheKey(EncryptedBlobRef ref) {
    final String safeId = ref.blobId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final String safeSha = ref.sha256Ciphertext.length >= 12
        ? ref.sha256Ciphertext.substring(0, 12)
        : ref.sha256Ciphertext;
    return '${safeId}_$safeSha.cache';
  }

  Future<Uint8List?> _getFromCache(
    LocalDeviceIdentity identity,
    EncryptedBlobRef ref,
  ) async {
    final String key = _cacheKey(ref);
    final Uint8List? inMem = _memoryCache.remove(key);
    if (inMem != null) {
      // Touch for LRU ordering.
      _memoryCache[key] = inMem;
      return inMem;
    }
    final Directory? dir = await _resolveCacheDir();
    if (dir == null) {
      return null;
    }
    final File file = File('${dir.path}${Platform.pathSeparator}$key');
    if (!await file.exists()) {
      return null;
    }
    try {
      final Uint8List ciphertextWithTag = await file.readAsBytes();
      final Uint8List plaintext = await _decryptWithRef(
        identity: identity,
        ref: ref,
        ciphertextWithTag: ciphertextWithTag,
      );
      _putInMemory(key, plaintext);
      return plaintext;
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
      return null;
    }
  }

  Future<void> _putInCache(
    EncryptedBlobRef ref, {
    required Uint8List plaintext,
    required Uint8List ciphertext,
  }) async {
    final String key = _cacheKey(ref);
    _putInMemory(key, plaintext);
    final Directory? dir = await _resolveCacheDir();
    if (dir == null) {
      return;
    }
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final File file = File('${dir.path}${Platform.pathSeparator}$key');
      await file.writeAsBytes(ciphertext, flush: true);
      await _evictDiskCacheIfNeeded(dir);
    } catch (_) {
      // Non-fatal: in-memory cache still serves the current session.
    }
  }

  void _putInMemory(String key, Uint8List bytes) {
    final Uint8List? existing = _memoryCache.remove(key);
    if (existing != null) {
      _memoryCacheBytes -= existing.length;
    }
    final int memCap = maxCacheBytes ~/ 4;
    if (bytes.length > memCap) {
      return;
    }
    while (_memoryCacheBytes + bytes.length > memCap &&
        _memoryCache.isNotEmpty) {
      final String oldestKey = _memoryCache.keys.first;
      final Uint8List? removed = _memoryCache.remove(oldestKey);
      if (removed != null) {
        _memoryCacheBytes -= removed.length;
      }
    }
    _memoryCache[key] = bytes;
    _memoryCacheBytes += bytes.length;
  }

  void _removeFromMemoryByBlobId(String blobId) {
    final String prefix =
        '${blobId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}_';
    final List<String> toRemove = _memoryCache.keys
        .where((String k) => k.startsWith(prefix))
        .toList(growable: false);
    for (final String k in toRemove) {
      final Uint8List? removed = _memoryCache.remove(k);
      if (removed != null) {
        _memoryCacheBytes -= removed.length;
      }
    }
  }

  Future<void> _removeFromDiskByBlobId(String blobId) async {
    final Directory? dir = await _resolveCacheDir();
    if (dir == null || !await dir.exists()) {
      return;
    }
    final String prefix =
        '${blobId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}_';
    try {
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is File && entity.uri.pathSegments.last.startsWith(prefix)) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  Future<void> _evictDiskCacheIfNeeded(Directory dir) async {
    final List<({File file, int size, DateTime modified})> entries =
        <({File file, int size, DateTime modified})>[];
    int total = 0;
    await for (final FileSystemEntity entity in dir.list()) {
      if (entity is File) {
        final FileStat stat = await entity.stat();
        total += stat.size;
        entries.add((file: entity, size: stat.size, modified: stat.modified));
      }
    }
    if (total <= maxCacheBytes) {
      return;
    }
    entries.sort((a, b) => a.modified.compareTo(b.modified));
    for (final entry in entries) {
      if (total <= maxCacheBytes) {
        break;
      }
      try {
        await entry.file.delete();
        total -= entry.size;
      } catch (_) {}
    }
  }

  Future<Directory?> _resolveCacheDir() async {
    final Future<Directory?> Function()? resolver = cacheDirResolver;
    if (resolver == null) {
      return null;
    }
    try {
      return await resolver();
    } catch (_) {
      return null;
    }
  }
}
