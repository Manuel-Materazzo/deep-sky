import 'dart:io' show Directory;

import 'package:deep_sky/data/blob_api_client.dart';
import 'package:deep_sky/data/couple_api_client.dart';
import 'package:deep_sky/data/drawing_layer_compositor.dart';
import 'package:deep_sky/data/encrypted_blob_service.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/pairing_and_sync_repository.dart';
import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/platform/native_bridge.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Headless E2EE background sync executed inside the `deepSkyBackgroundSyncMain`
/// Flutter isolate spawned by `BackgroundWidgetSyncWorker` (`S5b-AND-02`, `ADR-0015`).
///
/// Reuses 100% of Dart E2EE crypto (`ADR-0012`, `EncryptedBlobService`, `SceneStateMapper`),
/// reconciles `CountdownReminderCoordinator`, refreshes `HomeWidgetCoordinator` +
/// `CountdownWidgetProvider`, and updates opted-in `FLAG_LOCK` wallpaper.
Future<bool> runHeadlessBackgroundWidgetSync({
  SecureKeyStore? keyStore,
  DeepSkyCrypto? crypto,
  http.Client? httpClient,
  NativeBridge? nativeBridge,
  DateTime Function()? clockUtc,
  DateTime Function()? clockLocal,
  bool closeHttpClientOnFinish = true,
}) async {
  final SecureKeyStore resolvedKeyStore = keyStore ?? FlutterSecureKeyStore();
  final DeepSkyCrypto resolvedCrypto = crypto ?? DeepSkyCrypto();
  final http.Client resolvedHttp = httpClient ?? http.Client();
  final NativeBridge resolvedBridge = nativeBridge ?? const NativeBridge();
  final DateTime Function() resolvedClockUtc =
      clockUtc ?? (() => DateTime.now().toUtc());
  final DateTime Function() resolvedClockLocal = clockLocal ?? DateTime.now;

  try {
    int clientVersionCode = 1;
    try {
      final PlatformCapabilities caps = await resolvedBridge
          .getPlatformCapabilities();
      clientVersionCode = caps.versionCode;
    } catch (_) {
      // Fallback safely if capabilities query is unavailable.
    }

    final PairingAndSyncRepository repository = PairingAndSyncRepository(
      keyStore: resolvedKeyStore,
      crypto: resolvedCrypto,
      clientFactory: (String baseUrl) => CoupleApiClient(
        baseUrl: baseUrl,
        httpClient: resolvedHttp,
        crypto: resolvedCrypto,
        clientVersionCode: clientVersionCode,
        protocolVersion: 1,
      ),
      localCache: EncryptedLocalCache(
        keyStore: resolvedKeyStore,
        resolveCacheRootDir: resolvedBridge.getOfflineCacheRootDir,
      ),
    );

    // R5b-04: Background worker must not reconcile/delete pending write-ahead
    // epoch rotation records while the foreground app may be committing them.
    final LocalDeviceIdentity? identity = await repository.loadIdentity();
    if (identity == null ||
        !identity.hasCoupleRoot ||
        !identity.pairingCompleted) {
      await resolvedBridge.clearCountdownReminders();
      await resolvedBridge.clearWidgetData();
      return true;
    }

    final LocalSceneViewState localViewState = await LocalSceneViewStateStore(
      resolvedKeyStore,
    ).load();
    final String languageCode = localViewState.languageCode ?? 'it';

    final SyncEventsSnapshot syncSnap;
    try {
      syncSnap = await repository.syncEventsWithOfflineFallback(
        reconcileRotation: false,
      );
    } on ApiRequestException catch (ex) {
      if (ex.isDeviceUnknownOrRevoked) {
        await resolvedBridge.clearCountdownReminders();
        await _wipeBlobCacheDir(resolvedBridge);
        await resolvedBridge.clearWidgetData();
        return true;
      }
      return false;
    }

    final LocalDeviceIdentity latestIdentity =
        (await repository.loadIdentity()) ?? identity;

    final Map<String, String> deviceSlots = <String, String>{};
    String? partnerLabel;
    if (!syncSnap.isOffline) {
      try {
        final List<DeviceSummary> devices = await repository.listDevices();
        for (final DeviceSummary dev in devices) {
          if (dev.memberSlot != null && dev.memberSlot!.isNotEmpty) {
            deviceSlots[dev.deviceId] = dev.memberSlot!;
          }
          if (partnerLabel == null &&
              dev.revokedAt == null &&
              dev.label.trim().isNotEmpty) {
            final bool isPartner = latestIdentity.memberSlot != null
                ? (dev.memberSlot != null &&
                      dev.memberSlot != latestIdentity.memberSlot)
                : (dev.deviceId != latestIdentity.deviceId);
            if (isPartner) {
              partnerLabel = dev.label.trim();
            }
          }
        }
      } catch (_) {
        // Non-fatal: derive state with available slots.
      }
    }

    final DateTime nowUtc = resolvedClockUtc();
    final DateTime nowLocal = resolvedClockLocal();
    final SceneStateSnapshot sceneState = const SceneStateMapper().derive(
      events: syncSnap.events,
      localDeviceId: latestIdentity.deviceId,
      coupleId: latestIdentity.coupleId,
      localMemberSlot: latestIdentity.memberSlot,
      deviceSlots: deviceSlots,
      localViewState: localViewState,
      nowUtc: nowUtc,
      nowLocal: nowLocal,
    );

    final List<CountdownReminderSpec> reminderSpecs = buildCountdownReminders(
      sceneState.countdowns,
      nowUtc: nowUtc,
    );
    await resolvedBridge.syncCountdownReminders(reminderSpecs);

    final WidgetCapabilities widgetCaps = await resolvedBridge
        .getWidgetCapabilities();
    final bool hasActiveWidgetSurface =
        widgetCaps.activeWidgetCount > 0 ||
        widgetCaps.lockScreenWallpaperEnabled ||
        localViewState.lockScreenWallpaperEnabled;
    if (!hasActiveWidgetSurface) {
      return true;
    }

    final bool wallpaperOnly =
        widgetCaps.activeWidgetCount == 0 &&
        (widgetCaps.lockScreenWallpaperEnabled ||
            localViewState.lockScreenWallpaperEnabled);
    final WidgetProjection projection = WidgetProjectionMapper.build(
      paired: true,
      homeCountdown: sceneState.homeCountdown,
      latestActiveDrawing: sceneState.latestActiveDrawing,
      languageCode: languageCode,
      isNight: sceneState.skyPeriod != SkyPeriod.day,
      skyPeriod: sceneState.skyPeriod,
      discreetHomeWidgets: wallpaperOnly
          ? true
          : localViewState.discreetHomeWidgets,
      showFullDetailsOnLockScreen: localViewState.showFullDetailsOnLockScreen,
      nowUtc: nowUtc,
      partnerLabel: partnerLabel,
    );

    final EncryptedBlobService blobService = EncryptedBlobService(
      apiClient: BlobApiClient(
        baseUrl: latestIdentity.serverUrl,
        httpClient: resolvedHttp,
        crypto: resolvedCrypto,
        clientVersionCode: clientVersionCode,
        protocolVersion: 1,
      ),
      crypto: resolvedCrypto,
      cacheDirResolver: () async {
        final String? dirPath = await resolvedBridge.getBlobCacheRootDir();
        if (dirPath == null || dirPath.isEmpty) {
          return null;
        }
        return Directory(dirPath);
      },
    );

    Uint8List? thumbnailBytes;
    final SharedCountdown? active = sceneState.homeCountdown;
    if (active != null &&
        active.coverBlob != null &&
        !projection.isDiscreetOnly &&
        projection.countdown?.hasCoverThumbnail == true) {
      try {
        final Uint8List rawCover = await blobService.loadDecryptedBlob(
          identity: latestIdentity,
          ref: active.coverBlob!,
        );
        thumbnailBytes = WidgetProjectionMapper.downscaleCoverThumbnail(
          rawCover,
        );
      } catch (_) {
        // Fall back gracefully to twilight-blush gradient in widget if cover fetch fails.
      }
    }

    Uint8List? drawingPreviewBytes;
    final SharedDrawing? activeDrawing = sceneState.latestActiveDrawing;
    if (activeDrawing != null &&
        !projection.isDiscreetOnly &&
        projection.drawing?.hasPreviewImage == true) {
      try {
        drawingPreviewBytes = await DrawingLayerCompositor.buildWidgetPreviewPng(
          blobService: blobService,
          identity: latestIdentity,
          drawing: activeDrawing,
        );
      } catch (_) {
        // Fall back gracefully if a turn blob fails to fetch headlessly.
      }
    }

    await resolvedBridge.syncWidgetSnapshot(
      projection,
      coverThumbnailBytes: thumbnailBytes,
      drawingPreviewBytes: drawingPreviewBytes,
      fromBackground: true,
    );
    return true;
  } catch (_) {
    return false;
  } finally {
    if (closeHttpClientOnFinish) {
      resolvedHttp.close();
    }
  }
}

Future<void> _wipeBlobCacheDir(NativeBridge bridge) async {
  try {
    final String? dirPath = await bridge.getBlobCacheRootDir();
    if (dirPath == null || dirPath.isEmpty) {
      return;
    }
    final Directory dir = Directory(dirPath);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  } catch (_) {
    // Best-effort cleanup.
  }
}

/// Signals completion back to Android `BackgroundWidgetSyncWorker` (`ADR-0015`).
Future<void> notifyBackgroundSyncWorkerComplete({
  required bool ok,
  MethodChannel channel = const MethodChannel(
    'com.vectevo.deep_sky/background_sync',
  ),
}) async {
  try {
    await channel.invokeMethod<void>('complete', <String, Object?>{'ok': ok});
  } catch (_) {
    // Ignore when invoked outside BackgroundWidgetSyncWorker.
  }
}
