import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/background_widget_sync.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/platform/native_bridge.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/screens/settings_page.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

class _RecordingWidgetNativeBridge extends NativeBridge {
  final List<WidgetProjection> syncedProjections = <WidgetProjection>[];
  final List<Uint8List?> syncedThumbnails = <Uint8List?>[];
  final List<bool> fromBackgroundFlags = <bool>[];
  int clearWidgetDataCalls = 0;
  int clearRemindersCalls = 0;
  int requestPinCalls = 0;
  final List<CountdownWidgetVariant> pinnedVariants =
      <CountdownWidgetVariant>[];
  int requestPinDrawingCalls = 0;
  final List<CountdownWidgetVariant> pinnedDrawingVariants =
      <CountdownWidgetVariant>[];
  int applyWallpaperCalls = 0;
  int clearWallpaperCalls = 0;
  bool pinShouldSucceed = true;
  bool applyShouldSucceed = true;
  bool clearShouldSucceed = true;
  int activeWidgetCount = 1;
  bool lockWallpaperEnabled = false;
  LockScreenBackdropMode backdropMode = LockScreenBackdropMode.sky;
  int offsetPercent = 58;
  int horizontalOffsetPercent = 50;
  LockScreenCardShape cardShape = LockScreenCardShape.card;
  int scalePercent = 100;
  bool lockCountdownEnabled = true;
  bool lockDrawingEnabled = false;
  LockScreenCardShape drawingShape = LockScreenCardShape.card;
  int drawingScalePercent = 100;
  int drawingHorizontalOffsetPercent = 50;
  int drawingVerticalOffsetPercent = 76;
  bool hasBasePhoto = false;
  Uint8List? pickedPreviewBytes;

  @override
  Future<PlatformCapabilities> getPlatformCapabilities() async =>
      const PlatformCapabilities(
        packageName: 'com.vectevo.deep_sky',
        androidApiLevel: 35,
        versionName: '1.4.0',
        versionCode: 5,
        supportsRequestInstallPackages: false,
      );

  @override
  Future<bool> syncWidgetSnapshot(
    WidgetProjection projection, {
    Uint8List? coverThumbnailBytes,
    Uint8List? drawingPreviewBytes,
    bool fromBackground = false,
  }) async {
    syncedProjections.add(projection);
    syncedThumbnails.add(coverThumbnailBytes);
    fromBackgroundFlags.add(fromBackground);
    return true;
  }

  @override
  Future<void> clearWidgetData() async {
    clearWidgetDataCalls++;
    lockWallpaperEnabled = false;
    hasBasePhoto = false;
  }

  @override
  Future<void> clearCountdownReminders() async {
    clearRemindersCalls++;
  }

  @override
  Future<bool> requestPinCountdownWidget({
    CountdownWidgetVariant variant = CountdownWidgetVariant.card,
  }) async {
    requestPinCalls++;
    pinnedVariants.add(variant);
    return pinShouldSucceed;
  }

  @override
  Future<bool> requestPinDrawingWidget({
    CountdownWidgetVariant variant = CountdownWidgetVariant.card,
  }) async {
    requestPinDrawingCalls++;
    pinnedDrawingVariants.add(variant);
    return pinShouldSucceed;
  }

  @override
  Future<WidgetCapabilities> getWidgetCapabilities() async =>
      WidgetCapabilities(
        supported: true,
        canPinAppWidget: true,
        activeWidgetCount: activeWidgetCount,
        supportsLockScreenWidgets: false,
        supportsLockScreenWallpaper: true,
        lockScreenWallpaperEnabled: lockWallpaperEnabled,
        backdropMode: backdropMode,
        verticalOffsetPercent: offsetPercent,
        horizontalOffsetPercent: horizontalOffsetPercent,
        cardShape: cardShape,
        scalePercent: scalePercent,
        lockCountdownEnabled: lockCountdownEnabled,
        lockDrawingEnabled: lockDrawingEnabled,
        drawingShape: drawingShape,
        drawingScalePercent: drawingScalePercent,
        drawingHorizontalOffsetPercent: drawingHorizontalOffsetPercent,
        drawingVerticalOffsetPercent: drawingVerticalOffsetPercent,
        hasLockScreenBasePhoto: hasBasePhoto,
      );

  @override
  Future<Uint8List?> pickLockScreenBasePhoto() async {
    if (pickedPreviewBytes != null) {
      hasBasePhoto = true;
    }
    return pickedPreviewBytes;
  }

  @override
  Future<Uint8List?> loadLockScreenBasePhotoPreview() async =>
      hasBasePhoto ? pickedPreviewBytes : null;

  @override
  Future<bool> applyLockScreenWallpaper({
    required bool enabled,
    required LockScreenBackdropMode backdropMode,
    required int verticalOffsetPercent,
    int horizontalOffsetPercent = 50,
    LockScreenCardShape cardShape = LockScreenCardShape.card,
    int scalePercent = 100,
    bool? countdownEnabled,
    bool? drawingEnabled,
    LockScreenCardShape? drawingShape,
    int? drawingScalePercent,
    int? drawingHorizontalOffsetPercent,
    int? drawingVerticalOffsetPercent,
  }) async {
    applyWallpaperCalls++;
    if (!applyShouldSucceed) {
      return false;
    }
    lockWallpaperEnabled = enabled;
    this.backdropMode = backdropMode;
    offsetPercent = verticalOffsetPercent;
    this.horizontalOffsetPercent = horizontalOffsetPercent;
    this.cardShape = cardShape;
    this.scalePercent = scalePercent;
    if (countdownEnabled != null) {
      lockCountdownEnabled = countdownEnabled;
    }
    if (drawingEnabled != null) {
      lockDrawingEnabled = drawingEnabled;
    }
    if (drawingShape != null) {
      this.drawingShape = drawingShape;
    }
    if (drawingScalePercent != null) {
      this.drawingScalePercent = drawingScalePercent;
    }
    if (drawingHorizontalOffsetPercent != null) {
      this.drawingHorizontalOffsetPercent = drawingHorizontalOffsetPercent;
    }
    if (drawingVerticalOffsetPercent != null) {
      this.drawingVerticalOffsetPercent = drawingVerticalOffsetPercent;
    }
    return enabled;
  }

  @override
  Future<bool> clearLockScreenWallpaper({bool deleteBasePhoto = false}) async {
    clearWallpaperCalls++;
    if (!clearShouldSucceed) {
      return false;
    }
    lockWallpaperEnabled = false;
    if (deleteBasePhoto) {
      hasBasePhoto = false;
      pickedPreviewBytes = null;
    }
    return true;
  }
}

Future<LocalDeviceIdentity> _seedIdentity(
  InMemorySecureKeyStore store, {
  String coupleId = 'couple-5b',
  String deviceId = 'dev-a-5b',
}) async {
  final DeepSkyCrypto crypto = DeepSkyCrypto();
  final authKp = await crypto.generateDeviceAuthKeyPair();
  final kemKp = await crypto.generateDeviceKemKeyPair();
  final LocalDeviceIdentity id = LocalDeviceIdentity(
    serverUrl: 'https://couple.example.test',
    coupleId: coupleId,
    deviceId: deviceId,
    deviceLabel: 'Phone A',
    authPrivateKeySeed: Uint8List.fromList(
      await authKp.extractPrivateKeyBytes(),
    ),
    authPublicKey: Uint8List.fromList((await authKp.extractPublicKey()).bytes),
    kemPrivateKey: Uint8List.fromList(await kemKp.extractPrivateKeyBytes()),
    kemPublicKey: Uint8List.fromList((await kemKp.extractPublicKey()).bytes),
    recoverySeed: Uint8List.fromList(List<int>.generate(32, (int i) => i + 11)),
    pairingCompleted: true,
    nameSetupCompleted: true,
    recoverySavedConfirmed: true,
    memberSlot: 'A',
  );
  await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));
  return id;
}

Uint8List _sampleJpegBytes(int width, int height) {
  final img.Image canvas = img.Image(width: width, height: height);
  img.fill(canvas, color: img.ColorRgb8(244, 114, 182));
  return Uint8List.fromList(img.encodeJpg(canvas, quality: 85));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String manifestRaw = File('content/packs/v1/manifest.json')
      .readAsStringSync();

  test(
    'controller pushes widget projection on mutations and wipes on unpair',
    () async {
      final InMemorySecureKeyStore store = InMemorySecureKeyStore();
      await _seedIdentity(store);
      final _RecordingWidgetNativeBridge bridge =
          _RecordingWidgetNativeBridge();

      final List<Map<String, Object?>> stored = <Map<String, Object?>>[];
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
          final Map<String, Object?> row = <String, Object?>{
            ...body,
            'coupleId': 'couple-5b',
            'senderDeviceId': 'dev-a-5b',
            'seq': stored.length + 1,
            'createdAtServer': DateTime.now().toUtc().toIso8601String(),
          };
          stored.add(row);
          return http.Response(jsonEncode(row), 201);
        }
        if (req.url.path == '/api/v1/pairing/devices') {
          return http.Response('[]', 200);
        }
        if (req.url.path == '/api/v1/pairing/unpair' && req.method == 'POST') {
          return http.Response('', 204);
        }
        return http.Response('{}', 200);
      });

      final DateTime fixedNow = DateTime.utc(2026, 12, 8, 12, 0);
      final DeepSkyController ctrl = DeepSkyController(
        keyStore: store,
        httpClient: server,
        nativeBridge: bridge,
        loadAssetString: (_) async => manifestRaw,
        clockUtc: () => fixedNow,
        clockLocal: () => fixedNow,
        enableSkyRefreshTimer: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      await ctrl.refreshWidgetCapabilities();
      await Future<void>.delayed(Duration.zero);

      expect(bridge.syncedProjections, isNotEmpty);
      expect(bridge.syncedProjections.last.countdown, isNull);

      await ctrl.upsertCountdown(
        title: 'Weekend al lago',
        emoji: '⛰️',
        location: 'Como',
        targetAtUtc: fixedNow.add(const Duration(days: 3)),
      );
      expect(bridge.syncedProjections.last.countdown?.title, 'Weekend al lago');
      expect(bridge.syncedProjections.last.countdown?.location, 'Como');

      // Enabling discreet Home widgets redacts title/location immediately.
      await ctrl.setDiscreetHomeWidgets(true);
      expect(bridge.syncedProjections.last.isDiscreetOnly, isTrue);
      expect(bridge.syncedProjections.last.countdown?.title, isNull);
      expect(bridge.syncedProjections.last.countdown?.location, isNull);

      // Unpair wipes widgets & lock-screen wallpaper (`S-03`, `R5b-02` wipes before and after reset).
      await ctrl.unpairCouple();
      expect(bridge.clearWidgetDataCalls, greaterThanOrEqualTo(1));
    },
  );

  test('R5b-02 and R5b-08: unpair blocks in-flight widget sync and resets privacy opt-ins', () async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    await _seedIdentity(store);
    final _RecordingWidgetNativeBridge bridge = _RecordingWidgetNativeBridge();
    final Completer<void> unpairGate = Completer<void>();

    final MockClient server = MockClient((http.Request req) async {
      if (req.url.path == '/api/v1/system/compatibility') {
        return http.Response(
          '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
        return http.Response(
          '{"items":[],"nextAfterSeq":0,"hasMore":false,"coupleKeyEpoch":1}',
          200,
        );
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response('[]', 200);
      }
      if (req.url.path == '/api/v1/pairing/unpair' && req.method == 'POST') {
        await unpairGate.future;
        return http.Response('', 204);
      }
      return http.Response('{}', 200);
    });

    final DeepSkyController ctrl = DeepSkyController(
      keyStore: store,
      httpClient: server,
      nativeBridge: bridge,
      loadAssetString: (_) async => manifestRaw,
      enableSkyRefreshTimer: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    await ctrl.setShowFullDetailsOnLockScreen(true);
    await ctrl.setLockScreenWallpaperEnabled(true);
    await ctrl.setDiscreetHomeWidgets(true);
    final int syncedBeforeUnpair = bridge.syncedProjections.length;

    final Future<void> unpairFuture = ctrl.unpairCouple();
    // Attempt a sync while unpair is awaiting server confirmation.
    await ctrl.setDiscreetHomeWidgets(false);
    unpairGate.complete();
    await unpairFuture;

    expect(ctrl.phase, AppBootPhase.unpaired);
    expect(bridge.syncedProjections.length, syncedBeforeUnpair);
    expect(ctrl.localSceneViewState.showFullDetailsOnLockScreen, isFalse);
    expect(ctrl.localSceneViewState.lockScreenWallpaperEnabled, isFalse);
    expect(ctrl.localSceneViewState.discreetHomeWidgets, isFalse);
    expect(bridge.clearWidgetDataCalls, greaterThanOrEqualTo(1));
  });

  test('R5b-09: failed unpair keeps widget data intact', () async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    await _seedIdentity(store);
    final _RecordingWidgetNativeBridge bridge = _RecordingWidgetNativeBridge();

    final MockClient server = MockClient((http.Request req) async {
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
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response('[]', 200);
      }
      if (req.url.path == '/api/v1/pairing/unpair' && req.method == 'POST') {
        return http.Response('{"message":"offline"}', 503);
      }
      return http.Response('{}', 200);
    });

    final DeepSkyController ctrl = DeepSkyController(
      keyStore: store,
      httpClient: server,
      nativeBridge: bridge,
      loadAssetString: (_) async => manifestRaw,
      enableSkyRefreshTimer: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    await ctrl.unpairCouple();
    expect(ctrl.phase, AppBootPhase.paired);
    expect(bridge.clearWidgetDataCalls, 0);
  });

  test(
    'R5b-10: failed wallpaper apply or clear reports error feedback',
    () async {
      final InMemorySecureKeyStore store = InMemorySecureKeyStore();
      await _seedIdentity(store);
      final _RecordingWidgetNativeBridge bridge = _RecordingWidgetNativeBridge()
        ..applyShouldSucceed = false;

      final MockClient server = MockClient((http.Request req) async {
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
        if (req.url.path == '/api/v1/pairing/devices') {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 200);
      });

      final DeepSkyController ctrl = DeepSkyController(
        keyStore: store,
        httpClient: server,
        nativeBridge: bridge,
        loadAssetString: (_) async => manifestRaw,
        enableSkyRefreshTimer: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      await ctrl.setLockScreenWallpaperEnabled(true);
      expect(ctrl.widgetFeedbackIsError, isTrue);
      expect(ctrl.localSceneViewState.lockScreenWallpaperEnabled, isFalse);

      bridge.applyShouldSucceed = true;
      await ctrl.setLockScreenWallpaperEnabled(true);
      expect(ctrl.widgetFeedbackIsError, isFalse);
      expect(ctrl.localSceneViewState.lockScreenWallpaperEnabled, isTrue);

      bridge.clearShouldSucceed = false;
      await ctrl.clearLockScreenWallpaper();
      expect(ctrl.widgetFeedbackIsError, isTrue);
      expect(ctrl.localSceneViewState.lockScreenWallpaperEnabled, isTrue);
    },
  );

  test(
    'R5b-06: inactive widget and wallpaper skip syncing plaintext projections',
    () async {
      final InMemorySecureKeyStore store = InMemorySecureKeyStore();
      await _seedIdentity(store);
      final _RecordingWidgetNativeBridge bridge = _RecordingWidgetNativeBridge()
        ..activeWidgetCount = 0;

      final MockClient server = MockClient((http.Request req) async {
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
        if (req.url.path == '/api/v1/pairing/devices') {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 200);
      });

      final DeepSkyController ctrl = DeepSkyController(
        keyStore: store,
        httpClient: server,
        nativeBridge: bridge,
        loadAssetString: (_) async => manifestRaw,
        enableSkyRefreshTimer: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      expect(bridge.syncedProjections, isEmpty);
    },
  );

  test(
    'R5b-04: concurrent EncryptedLocalCache writes do not collide on temp file',
    () async {
      final Directory tmpDir = await Directory.systemTemp.createTemp(
        'deep_sky_cache_race_',
      );
      addTearDown(() => tmpDir.delete(recursive: true));

      final InMemorySecureKeyStore store = InMemorySecureKeyStore();
      final EncryptedLocalCache cacheA = EncryptedLocalCache(
        keyStore: store,
        resolveCacheRootDir: () async => tmpDir.path,
      );
      final EncryptedLocalCache cacheB = EncryptedLocalCache(
        keyStore: store,
        resolveCacheRootDir: () async => tmpDir.path,
      );
      final Uint8List rootKey = Uint8List.fromList(
        List<int>.generate(32, (int i) => i + 1),
      );

      for (int i = 0; i < 12; i++) {
        await Future.wait(<Future<void>>[
          cacheA.saveEvents(
            coupleRootKey: rootKey,
            coupleId: 'couple-race',
            entries: const <CachedEventEntry>[],
            lastSeq: i,
          ),
          cacheB.saveEvents(
            coupleRootKey: rootKey,
            coupleId: 'couple-race',
            entries: const <CachedEventEntry>[],
            lastSeq: i + 100,
          ),
        ]);
      }

      final CachedEventsSnapshot loaded = await cacheA.loadSnapshot(
        coupleRootKey: rootKey,
        coupleId: 'couple-race',
      );
      expect(loaded.events, isEmpty);
    },
  );

  test('runHeadlessBackgroundWidgetSync decrypts countdown + thumbnail and wipes on 401', () async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final LocalDeviceIdentity id = await _seedIdentity(store);
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final Uint8List rootKey = await crypto.deriveCoupleRootKey(
      id.recoverySeed!,
    );
    final DateTime fixedNow = DateTime.utc(2026, 12, 8, 12, 0);

    final Uint8List coverBytes = _sampleJpegBytes(800, 450);
    final encryptedBlob = await crypto.encryptBlob(
      epochSecret: rootKey,
      coupleId: id.coupleId,
      blobId: 'blob-bg-1',
      keyEpoch: 1,
      plaintext: coverBytes,
    );
    final EncryptedEnvelope env = await crypto.encryptEnvelope(
      rootKey: rootKey,
      coupleId: id.coupleId,
      envelopeId: 'env-cd-1',
      senderDeviceId: 'dev-partner',
      channel: EnvelopeChannel.event,
      keyEpoch: 1,
      payload: DecryptedEnvelopePayload(
        schemaVersion: 1,
        eventType: 'countdown_upsert',
        authorDeviceId: 'dev-partner',
        authorMemberSlot: 'B',
        createdAtClient: fixedNow,
        body: <String, Object?>{
          'countdownId': 'cd-bg-1',
          'title': 'Natale Insieme',
          'emoji': '🚂',
          'location': 'Giovinazzo',
          'targetAtUtc': fixedNow
              .add(const Duration(days: 2))
              .toIso8601String(),
          'coverBlob': <String, Object?>{
            'blobId': 'blob-bg-1',
            'keyEpoch': 1,
            'nonceBase64': base64UrlEncode(encryptedBlob.nonce),
            'sha256Ciphertext': encryptedBlob.sha256Hex,
            'mimeType': 'image/jpeg',
            'sizeBytes': encryptedBlob.ciphertextWithTag.length,
          },
          'todos': const <Object?>[],
          'deletedTodoIds': const <String>[],
          'updatedAtUtc': fixedNow.toIso8601String(),
        },
      ),
    );

    bool revokeDevice = false;
    final MockClient server = MockClient((http.Request req) async {
      if (revokeDevice) {
        return http.Response('{"code":"DEVICE_REVOKED"}', 401);
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                ...env.toUploadJson(),
                'coupleId': id.coupleId,
                'senderDeviceId': 'dev-partner',
                'seq': 1,
                'createdAtServer': fixedNow.toIso8601String(),
              },
            ],
            'nextAfterSeq': 1,
            'hasMore': false,
            'coupleKeyEpoch': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'deviceId': 'dev-partner',
              'label': 'Anna',
              'enrolledVia': 'INVITE_JOIN',
              'memberSlot': 'B',
              'approved': true,
              'createdAt': fixedNow.toIso8601String(),
            },
          ]),
          200,
        );
      }
      if (req.url.path == '/api/v1/blobs/blob-bg-1' && req.method == 'GET') {
        return http.Response.bytes(encryptedBlob.ciphertextWithTag, 200);
      }
      return http.Response('{}', 404);
    });

    final _RecordingWidgetNativeBridge bridge = _RecordingWidgetNativeBridge();
    final bool ok = await runHeadlessBackgroundWidgetSync(
      keyStore: store,
      crypto: crypto,
      httpClient: server,
      nativeBridge: bridge,
      clockUtc: () => fixedNow,
      clockLocal: () => fixedNow,
      closeHttpClientOnFinish: false,
    );

    expect(ok, isTrue);
    expect(bridge.syncedProjections, hasLength(1));
    expect(bridge.fromBackgroundFlags.single, isTrue);
    expect(bridge.syncedProjections.single.partnerInitial, 'A');
    expect(bridge.syncedProjections.single.countdown?.title, 'Natale Insieme');
    expect(bridge.syncedThumbnails.single, isNotNull);

    // Revoked device triggers clean wipe on next background wakeup (`S-03`).
    revokeDevice = true;
    final bool wipedOk = await runHeadlessBackgroundWidgetSync(
      keyStore: store,
      crypto: crypto,
      httpClient: server,
      nativeBridge: bridge,
      clockUtc: () => fixedNow,
      clockLocal: () => fixedNow,
    );
    expect(wipedOk, isTrue);
    expect(bridge.clearWidgetDataCalls, 1);
    expect(bridge.clearRemindersCalls, 1);
  });

  testWidgets(
    'SettingsPage renders WidgetSettingsCard in IT/EN, Light/Dark, and 200% text scale',
    (WidgetTester tester) async {
      final InMemorySecureKeyStore store = InMemorySecureKeyStore();
      final _RecordingWidgetNativeBridge bridge = _RecordingWidgetNativeBridge()
        ..pickedPreviewBytes = _sampleJpegBytes(200, 360);

      final MockClient server = MockClient((http.Request req) async {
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
        if (req.url.path == '/api/v1/pairing/devices') {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 200);
      });

      final DeepSkyController ctrl = DeepSkyController(
        keyStore: store,
        httpClient: server,
        nativeBridge: bridge,
        loadAssetString: (_) async => manifestRaw,
        enableSkyRefreshTimer: false,
      );
      addTearDown(ctrl.dispose);

      await tester.runAsync(() async {
        await _seedIdentity(store);
        await ctrl.initialize();
      });

      Widget buildSettingsApp({required ThemeMode themeMode}) {
        return MaterialApp(
          key: ValueKey<ThemeMode>(themeMode),
          theme: DeepSkyTheme.light(),
          darkTheme: DeepSkyTheme.dark(),
          themeMode: themeMode,
          builder: (BuildContext context, Widget? child) {
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            );
          },
          home: SettingsPage(controller: ctrl),
        );
      }

      await tester.pumpWidget(buildSettingsApp(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();

      final Finder widgetsSection = find.byKey(
        const Key('settings-section-widgets'),
      );
      await tester.scrollUntilVisible(
        widgetsSection,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(widgetsSection);
      await tester.pumpAndSettle();

      final Finder scrollable = find.byType(Scrollable).last;
      final Finder widgetsCard = find.byKey(const Key('settings-widgets-card'));
      expect(widgetsCard, findsOneWidget);

      // Verify legacy redundant controls are gone from the overview page.
      expect(
        find.byKey(const Key('lock-screen-wallpaper-switch')),
        findsNothing,
      );
      expect(find.byKey(const Key('lock-screen-clear-button')), findsNothing);
      expect(
        find.byKey(const Key('lock-screen-open-editor-button')),
        findsNothing,
      );
      expect(find.byKey(const Key('lock-backdrop-sky-chip')), findsNothing);
      expect(find.byKey(const Key('lock-backdrop-photo-chip')), findsNothing);
      expect(
        find.byKey(const Key('lock-screen-pick-photo-button')),
        findsNothing,
      );

      // 1. Scalable Home Widget Gallery: pin Countdown (Card), then Drawing (Cardless).
      final Finder addWidgetBtn = find.byKey(
        const Key('add-home-widget-button'),
      );
      await tester.ensureVisible(addWidgetBtn);
      await tester.pumpAndSettle();
      await tester.tap(addWidgetBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('home-widget-gallery-sheet')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('widget-gallery-pin-button')));
      await tester.pumpAndSettle();
      expect(bridge.requestPinCalls, 1);
      expect(bridge.pinnedVariants.last, CountdownWidgetVariant.card);

      // Open gallery again, choose Drawing + Cardless style, and pin.
      await tester.tap(addWidgetBtn);
      await tester.pumpAndSettle();
      final Finder drawingTypeTile = find.byKey(
        const Key('widget-gallery-type-drawing'),
      );
      await tester.ensureVisible(drawingTypeTile);
      await tester.tap(drawingTypeTile);
      await tester.pumpAndSettle();
      final Finder cardlessStyleCard = find.byKey(
        const Key('widget-gallery-style-cardless'),
      );
      await tester.ensureVisible(cardlessStyleCard);
      await tester.tap(cardlessStyleCard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('widget-gallery-pin-button')));
      await tester.pumpAndSettle();
      expect(bridge.requestPinDrawingCalls, 1);
      expect(
        bridge.pinnedDrawingVariants.last,
        CountdownWidgetVariant.cardless,
      );

      // 2. Lock screen card uses a single button (Apply -> Remove), not a toggle.
      final Finder lockActionBtn = find.byKey(
        const Key('lock-screen-action-button'),
      );
      await tester.scrollUntilVisible(
        lockActionBtn,
        200,
        scrollable: scrollable,
      );
      await tester.ensureVisible(lockActionBtn);
      await tester.pumpAndSettle();
      await tester.tap(lockActionBtn);
      await tester.pumpAndSettle();
      expect(ctrl.localSceneViewState.lockScreenWallpaperEnabled, isTrue);
      expect(bridge.applyWallpaperCalls, greaterThanOrEqualTo(1));

      // Tapping the same action button while active removes the wallpaper cleanly.
      await tester.ensureVisible(lockActionBtn);
      await tester.pumpAndSettle();
      await tester.tap(lockActionBtn);
      await tester.pumpAndSettle();
      expect(ctrl.localSceneViewState.lockScreenWallpaperEnabled, isFalse);
      expect(bridge.clearWallpaperCalls, greaterThanOrEqualTo(1));

      // 3. Privacy card on the overview page holds both discreet switches (`S-02`).
      final Finder discreetHomeSwitch = find.byKey(
        const Key('discreet-home-widgets-switch'),
      );
      await tester.scrollUntilVisible(
        discreetHomeSwitch,
        200,
        scrollable: scrollable,
      );
      expect(discreetHomeSwitch, findsOneWidget);

      final Finder discreetLockSwitch = find.byKey(
        const Key('discreet-lock-screen-switch'),
      );
      await tester.scrollUntilVisible(
        discreetLockSwitch,
        200,
        scrollable: scrollable,
      );
      await tester.ensureVisible(discreetLockSwitch);
      await tester.pumpAndSettle();
      expect(discreetLockSwitch, findsOneWidget);
      // Lock screen discreet defaults to ON (`showFullDetailsOnLockScreen == false`).
      expect(ctrl.localSceneViewState.showFullDetailsOnLockScreen, isFalse);
      await tester.tap(discreetLockSwitch);
      await tester.pumpAndSettle();
      expect(ctrl.localSceneViewState.showFullDetailsOnLockScreen, isTrue);
      // Turn discreet back ON before entering the editor.
      await tester.ensureVisible(discreetLockSwitch);
      await tester.pumpAndSettle();
      await tester.tap(discreetLockSwitch);
      await tester.pumpAndSettle();
      expect(ctrl.localSceneViewState.showFullDetailsOnLockScreen, isFalse);

      // 4. Tap the preview image (single entry point) to open unified LockScreenEditorPage.
      final Finder previewFinder = find.byKey(
        const Key('lock-screen-wallpaper-preview'),
      );
      await tester.scrollUntilVisible(
        previewFinder,
        -250,
        scrollable: scrollable,
      );
      await tester.ensureVisible(previewFinder);
      await tester.pumpAndSettle();
      expect(previewFinder, findsOneWidget);
      await tester.tap(previewFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock-screen-editor-page')), findsOneWidget);

      // Verify discreet/full-detail toggle is NOT duplicated inside the editor.
      expect(
        find.byKey(const Key('lock-editor-full-details-switch')),
        findsNothing,
      );

      // Select Cardless then Square shape for Countdown, drag in 2D, and open fine-tune.
      final Finder editorScrollable = find.byType(Scrollable).last;
      final Finder cardlessChip = find.byKey(
        const Key('lock-shape-cardless-chip'),
      );
      await tester.scrollUntilVisible(
        cardlessChip,
        120,
        scrollable: editorScrollable,
      );
      await tester.ensureVisible(cardlessChip);
      await tester.pumpAndSettle();
      await tester.tap(cardlessChip);
      await tester.pumpAndSettle();

      final Finder squareChip = find.byKey(const Key('lock-shape-square-chip'));
      await tester.ensureVisible(squareChip);
      await tester.pumpAndSettle();
      await tester.tap(squareChip);
      await tester.pumpAndSettle();

      // Drag the widget across the interactive canvas in 2D (left + up).
      final Finder dragSurface = find.byKey(
        const Key('lock-editor-drag-surface'),
      );
      expect(dragSurface, findsOneWidget);
      await tester.drag(dragSurface, const Offset(-45, -35));
      await tester.pumpAndSettle();

      // Toggle fine-tune X/Y sliders and verify accessibility controls appear.
      final Finder fineTuneToggle = find.byKey(
        const Key('lock-editor-finetune-toggle'),
      );
      await tester.scrollUntilVisible(
        fineTuneToggle,
        120,
        scrollable: editorScrollable,
      );
      await tester.ensureVisible(fineTuneToggle);
      await tester.pumpAndSettle();
      await tester.tap(fineTuneToggle);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('lock-editor-x-slider')),
        120,
        scrollable: editorScrollable,
      );
      expect(find.byKey(const Key('lock-editor-x-slider')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('lock-editor-y-slider')),
        120,
        scrollable: editorScrollable,
      );
      expect(find.byKey(const Key('lock-editor-y-slider')), findsOneWidget);

      // Switch to Drawing layer pill and enable Drawing on lock screen.
      final Finder drawingLayerPill = find.byKey(
        const Key('lock-editor-layer-drawing'),
      );
      await tester.scrollUntilVisible(
        drawingLayerPill,
        -200,
        scrollable: editorScrollable,
      );
      await tester.ensureVisible(drawingLayerPill);
      await tester.pumpAndSettle();
      await tester.tap(drawingLayerPill);
      await tester.pumpAndSettle();
      final Finder layerEnabledSwitch = find.byKey(
        const Key('lock-editor-layer-enabled-switch'),
      );
      await tester.ensureVisible(layerEnabledSwitch);
      await tester.pumpAndSettle();
      await tester.tap(layerEnabledSwitch);
      await tester.pumpAndSettle();

      // Switch to Background tab inside the unified editor and pick personal photo.
      await tester.tap(find.byKey(const Key('lock-editor-tab-background')));
      await tester.pumpAndSettle();
      final Finder pickPhotoBtn = find.byKey(
        const Key('lock-editor-pick-photo-btn'),
      );
      await tester.ensureVisible(pickPhotoBtn);
      await tester.tap(pickPhotoBtn);
      await tester.pumpAndSettle();

      // Save layout via pinned bottom CTA.
      final Finder applyBtn = find.byKey(const Key('lock-editor-apply-button'));
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      expect(
        ctrl.localSceneViewState.lockScreenBackdropMode,
        LockScreenBackdropMode.photo,
      );
      expect(
        ctrl.localSceneViewState.lockScreenCardShape,
        LockScreenCardShape.square,
      );
      expect(ctrl.localSceneViewState.lockDrawingEnabled, isTrue);
      expect(
        ctrl.localSceneViewState.lockScreenHorizontalOffsetPercent,
        lessThan(50),
      );
      expect(
        ctrl.localSceneViewState.lockScreenVerticalOffsetPercent,
        lessThan(58),
      );

      // Switch to English + Light theme and verify zero overflow at 200% text scale.
      await tester.runAsync(() => ctrl.setLanguageCode('en'));
      await tester.pumpWidget(buildSettingsApp(themeMode: ThemeMode.light));
      await tester.pumpAndSettle();
      final Finder enTitle = find.text('Widgets & lock screen');
      await tester.scrollUntilVisible(
        enTitle,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(enTitle, findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-section-widgets')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-widgets-page')), findsOneWidget);
      expect(find.text('Home screen widgets'), findsOneWidget);
      expect(find.text('Privacy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
