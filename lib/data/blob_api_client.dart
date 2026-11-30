import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:deep_sky/data/couple_api_client.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:http/http.dart' as http;

class BlobUploadMetadata {
  const BlobUploadMetadata({
    required this.blobId,
    required this.keyEpoch,
    required this.sizeBytes,
    required this.sha256Ciphertext,
    required this.createdAt,
  });

  final String blobId;
  final int keyEpoch;
  final int sizeBytes;
  final String sha256Ciphertext;
  final DateTime createdAt;

  factory BlobUploadMetadata.fromJson(Map<String, Object?> json) {
    return BlobUploadMetadata(
      blobId: json['blobId'] as String,
      keyEpoch: (json['keyEpoch'] as num).toInt(),
      sizeBytes: (json['sizeBytes'] as num).toInt(),
      sha256Ciphertext: json['sha256Ciphertext'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
    );
  }
}

class BlobDownloadResponse {
  const BlobDownloadResponse({
    required this.ciphertext,
    required this.keyEpoch,
    required this.nonceBase64,
    this.etag,
  });

  final Uint8List ciphertext;
  final int keyEpoch;
  final String nonceBase64;
  final String? etag;
}

/// Ed25519-authenticated HTTP client for `/api/v1/blobs/{blobId}` (`S5-APP-01`, `ADR-0014`).
class BlobApiClient {
  BlobApiClient({
    required String baseUrl,
    http.Client? httpClient,
    DeepSkyCrypto? crypto,
    this.clientVersionCode = 1,
    this.protocolVersion = 1,
    this.requestTimeout = const Duration(seconds: 30),
  }) : _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _http = httpClient ?? http.Client(),
       _crypto = crypto ?? DeepSkyCrypto();

  final String _baseUrl;
  final http.Client _http;
  final DeepSkyCrypto _crypto;
  final int clientVersionCode;
  final int protocolVersion;
  final Duration requestTimeout;

  Future<BlobUploadMetadata> putBlob({
    required LocalDeviceIdentity identity,
    required String blobId,
    required int keyEpoch,
    required String nonceBase64,
    required Uint8List ciphertext,
  }) async {
    final String path = '/api/v1/blobs/$blobId';
    final Map<String, String> headers = await _signedHeaders(
      method: 'PUT',
      pathWithQuery: path,
      identity: identity,
      bodyBytes: ciphertext,
      extraHeaders: <String, String>{
        'Content-Type': 'application/octet-stream',
        'X-Blob-Key-Epoch': keyEpoch.toString(),
        'X-Blob-Nonce': nonceBase64,
      },
    );
    final http.Response res = await _http
        .put(Uri.parse('$_baseUrl$path'), headers: headers, body: ciphertext)
        .timeout(requestTimeout);
    _throwIfError(res);
    final Map<String, Object?> json =
        jsonDecode(res.body) as Map<String, Object?>;
    return BlobUploadMetadata.fromJson(json);
  }

  /// Downloads encrypted blob bytes; returns `null` when server replies `304 Not Modified`.
  Future<BlobDownloadResponse?> getBlob({
    required LocalDeviceIdentity identity,
    required String blobId,
    String? ifNoneMatchEtag,
  }) async {
    final String path = '/api/v1/blobs/$blobId';
    final Map<String, String> headers = await _signedHeaders(
      method: 'GET',
      pathWithQuery: path,
      identity: identity,
      bodyBytes: const <int>[],
      extraHeaders: <String, String>{
        if (ifNoneMatchEtag != null && ifNoneMatchEtag.isNotEmpty)
          'If-None-Match': ifNoneMatchEtag,
      },
    );
    final http.Response res = await _http
        .get(Uri.parse('$_baseUrl$path'), headers: headers)
        .timeout(requestTimeout);
    if (res.statusCode == 304) {
      return null;
    }
    _throwIfError(res);
    final int keyEpoch =
        int.tryParse(res.headers['x-blob-key-epoch'] ?? '') ?? 1;
    final String nonceB64 = res.headers['x-blob-nonce'] ?? '';
    return BlobDownloadResponse(
      ciphertext: Uint8List.fromList(res.bodyBytes),
      keyEpoch: keyEpoch,
      nonceBase64: nonceB64,
      etag: res.headers['etag'],
    );
  }

  Future<void> deleteBlob({
    required LocalDeviceIdentity identity,
    required String blobId,
  }) async {
    final String path = '/api/v1/blobs/$blobId';
    final Map<String, String> headers = await _signedHeaders(
      method: 'DELETE',
      pathWithQuery: path,
      identity: identity,
      bodyBytes: const <int>[],
    );
    final http.Response res = await _http
        .delete(Uri.parse('$_baseUrl$path'), headers: headers)
        .timeout(requestTimeout);
    if (res.statusCode == 404) {
      return;
    }
    _throwIfError(res);
  }

  Future<Map<String, String>> _signedHeaders({
    required String method,
    required String pathWithQuery,
    required LocalDeviceIdentity identity,
    required List<int> bodyBytes,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final int timestamp = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final String nonce = _crypto.generateUuidV4();
    final SimpleKeyPair authKp = await _crypto.deviceAuthKeyPairFromSeed(
      identity.authPrivateKeySeed,
    );
    final String signature = await _crypto.signHttpRequest(
      deviceAuthKeyPair: authKp,
      method: method,
      pathWithQuery: pathWithQuery,
      timestampSeconds: timestamp,
      nonce: nonce,
      bodyBytes: bodyBytes,
    );
    return <String, String>{
      'X-Client-Version-Code': clientVersionCode.toString(),
      'X-Protocol-Version': protocolVersion.toString(),
      'X-Device-Id': identity.deviceId,
      'X-Timestamp': timestamp.toString(),
      'X-Nonce': nonce,
      'X-Signature': signature,
      ...extraHeaders,
    };
  }

  static void _throwIfError(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return;
    }
    String msg = res.body;
    String? errCode;
    int minClient = 1;
    int minProto = 1;
    try {
      final Object? decoded = jsonDecode(res.body);
      if (decoded is Map<String, Object?>) {
        if (decoded['code'] is String) errCode = decoded['code']! as String;
        if (decoded['message'] is String) msg = decoded['message']! as String;
        if (decoded['minClientVersionCode'] is int) {
          minClient = decoded['minClientVersionCode']! as int;
        }
        if (decoded['minProtocolVersion'] is int) {
          minProto = decoded['minProtocolVersion']! as int;
        }
      }
    } catch (_) {}
    if (res.statusCode == 426) {
      throw ClientUpgradeRequiredException(
        message: msg,
        minClientVersionCode: minClient,
        minProtocolVersion: minProto,
      );
    }
    throw ApiRequestException(res.statusCode, msg, errorCode: errCode);
  }
}
