import 'dart:async';
import 'dart:io' show Directory, Platform, SocketException;
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:deep_sky/data/apk_update_service.dart';
import 'package:deep_sky/data/blob_api_client.dart';
import 'package:deep_sky/data/content_pack_service.dart';
import 'package:deep_sky/data/couple_api_client.dart';
import 'package:deep_sky/data/cover_photo_processor.dart';
import 'package:deep_sky/data/drawing_layer_compositor.dart';
import 'package:deep_sky/data/encrypted_blob_service.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/pairing_and_sync_repository.dart';
import 'package:deep_sky/data/push_api_client.dart';
import 'package:deep_sky/data/scene_manifest_parser.dart';
import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/content/content_pack_models.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/domain/pairing/invite_link_codec.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/platform/native_bridge.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/scene/asset_override_registry.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:deep_sky/scene/scene_manifest.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

enum AppBootPhase { loading, unpaired, waiting, paired, upgradeRequired }

/// Application-wide state coordinator for M2 flows:
/// pairing (`F-01`), recovery (`F-20`), thinking-of-you (`F-03`),
/// offline read-only fallback (`TC-07`), push (`SP-01`), and APK updates (`F-19`).
class DeepSkyController extends ChangeNotifier {
  DeepSkyController({
    SecureKeyStore? keyStore,
    DeepSkyCrypto? crypto,
    http.Client? httpClient,
    NativeBridge? nativeBridge,
    ContentPackService? contentPackService,
    Map<String, SimplePublicKey>? trustedContentPublicKeys,
    DateTime Function()? clockUtc,
    DateTime Function()? clockLocal,
    this._systemLocaleResolver,
    this._onHeartbeatHaptic,
    this._manifestParser = const SceneManifestParser(),
    this._sceneStateMapper = const SceneStateMapper(),
    Future<String> Function(String path)? loadAssetString,
    Future<PlatformCapabilities> Function()? loadCapabilities,
    int? clientVersionCode,
    this.protocolVersion = 1,
    this.defaultServerUrl = 'https://deepsky.vectevo.com',
    this.defaultUpdateSource = 'Manuel-Materazzo/deep-sky',
    this.trustedUpdatePublicKeyB64 =
        'MCowBQYDK2VwAyEAHDblTk6u65qfWgGXDDULNtIsR9JrXd1u4Pc6y7+Z+WM=',
    this.inviteAutoPollInterval = const Duration(seconds: 3),
    this.enableSkyRefreshTimer = true,
    this.thoughtSentBannerDuration = const Duration(seconds: 8),
    this.heartbeatPause,
  }) : _hasCustomNativeBridge = nativeBridge != null,
       _nativeBridge = nativeBridge ?? const NativeBridge(),
       _httpClient = httpClient ?? http.Client(),
       _loadAssetString = loadAssetString ?? rootBundle.loadString,
       _loadCapabilitiesOverride = loadCapabilities,
       _clientVersionCodeOverride = clientVersionCode,
       _clockUtc = clockUtc ?? (() => DateTime.now().toUtc()),
       _clockLocal = clockLocal ?? DateTime.now {
    final SecureKeyStore resolvedKeyStore = keyStore ?? FlutterSecureKeyStore();
    _keyStore = resolvedKeyStore;
    _crypto = crypto ?? DeepSkyCrypto();
    _localSceneStore = LocalSceneViewStateStore(resolvedKeyStore);
    _repository = PairingAndSyncRepository(
      keyStore: resolvedKeyStore,
      crypto: _crypto,
      clientFactory: _createApiClient,
      localCache: EncryptedLocalCache(
        keyStore: resolvedKeyStore,
        resolveCacheRootDir: _canQueryNativeChannels
            ? _nativeBridge.getOfflineCacheRootDir
            : null,
      ),
    );
    _updateService = ApkUpdateService(
      httpClient: _httpClient,
      nativeBridge: _nativeBridge,
    );
    _contentPackService =
        contentPackService ??
        ContentPackService(
          keyStore: resolvedKeyStore,
          trustedPublicKeys:
              trustedContentPublicKeys ??
              <String, SimplePublicKey>{
                'v1': ApkUpdateService.parseEd25519PublicKey(
                  trustedUpdatePublicKeyB64,
                ),
              },
          httpClient: _httpClient,
          manifestParser: _manifestParser,
          resolveStorageRootDir: _canQueryNativeChannels
              ? _nativeBridge.getContentPackRootDir
              : null,
          isConnectionUnmetered: _canQueryNativeChannels
              ? _nativeBridge.isConnectionUnmetered
              : null,
          appProtocolVersion: protocolVersion,
          clientVersionCode: clientVersionCode ?? 1,
        );
  }

  static const String _updateChannelStorageKey = 'deepsky.update.channel';
  static const String _pushPromptDismissedStorageKey =
      'deepsky.push.prompt_dismissed';
  static const String homePackManifestPath = 'content/packs/v1/manifest.json';
  static const String homePackAssetRoot = 'content/packs/v1';
  static const String pilotManifestPath =
      'content/packs/ds2_pilot/manifest.json';
  static const String pilotAssetRoot = 'content/packs/ds2_pilot';

  final http.Client _httpClient;
  final bool _hasCustomNativeBridge;
  final NativeBridge _nativeBridge;

  bool get _canQueryNativeChannels =>
      _hasCustomNativeBridge || (!kIsWeb && Platform.isAndroid);
  final SceneManifestParser _manifestParser;
  final SceneStateMapper _sceneStateMapper;
  EncryptedBlobService? _blobService;
  String? _blobServiceServerUrl;
  final Map<String, Uint8List> _countdownCoverBytesCache =
      <String, Uint8List>{};
  final Map<String, Uint8List> _countdownCoverThumbCache =
      <String, Uint8List>{};
  final Map<String, Uint8List> _drawingTurnBytesCache = <String, Uint8List>{};
  final Map<String, Uint8List> _drawingPreviewPngCache = <String, Uint8List>{};
  String? _lastSyncedRemindersSignature;
  String? _lastSyncedWidgetSignature;
  String? _inFlightWidgetCoverBlobId;
  bool _isUnpairing = false;
  final Set<String> _firedDesktopReminderIds = <String>{};
  int? _lastDesktopNotifiedPartnerSeq;

  WidgetCapabilities widgetCapabilities = const WidgetCapabilities();
  Uint8List? lockScreenBasePhotoPreview;
  bool widgetBusy = false;
  String? widgetFeedback;
  bool widgetFeedbackIsError = false;

  DateTime get currentNowUtc => _clockUtc();
  DateTime get currentNowLocal => _clockLocal();
  final Future<String> Function(String path) _loadAssetString;
  final Future<PlatformCapabilities> Function()? _loadCapabilitiesOverride;
  final int? _clientVersionCodeOverride;
  final DateTime Function() _clockUtc;

  /// Current UTC instant from the injectable controller clock (deterministic in tests).
  DateTime get nowUtc => _clockUtc();
  final DateTime Function() _clockLocal;
  DateTime get nowLocal => _clockLocal();
  final Locale? Function()? _systemLocaleResolver;
  final Future<void> Function()? _onHeartbeatHaptic;
  final bool enableSkyRefreshTimer;
  final Duration thoughtSentBannerDuration;
  final Duration? heartbeatPause;

  /// Effective Android `versionCode` sent in API compatibility headers.
  ///
  /// Uses the runtime value loaded from native [PlatformCapabilities] unless
  /// explicitly overridden (for example in tests).
  int get clientVersionCode =>
      _clientVersionCodeOverride ?? capabilities.versionCode;

  final int protocolVersion;
  final String defaultServerUrl;
  final String defaultUpdateSource;
  final String trustedUpdatePublicKeyB64;
  final Duration inviteAutoPollInterval;

  late final SecureKeyStore _keyStore;
  late final DeepSkyCrypto _crypto;
  late final LocalSceneViewStateStore _localSceneStore;
  late final PairingAndSyncRepository _repository;
  late final ApkUpdateService _updateService;
  late final ContentPackService _contentPackService;

  SceneManifest? _bundledManifest;
  String activePackAssetRoot = homePackAssetRoot;
  bool activePackIsFileSystem = false;
  bool contentPackUpdating = false;
  bool _backgroundContentPackDownloading = false;
  String? contentPackFeedback;
  String? contentPackRolledBackFrom;

  bool get isDownloadingUpdate =>
      updateDownloadProgress != null ||
      contentPackUpdating ||
      _backgroundContentPackDownloading;
  LocalSceneViewState localSceneViewState = const LocalSceneViewState();
  bool showThoughtSentBanner = false;
  String? lastSentThoughtNote;
  int thoughtSentBannerSequence = 0;
  int thoughtSentEventSequence = 0;
  int homeNavigationRequestSequence = 0;
  int drawingNavigationRequestSequence = 0;

  String get activePackVersion => sceneManifest?.packVersion ?? '1.1.0';

  AppBootPhase phase = AppBootPhase.loading;
  bool busy = false;
  bool isOffline = false;
  bool isDeviceRevoked = false;
  int quarantinedEnvelopeCount = 0;
  bool isNight = true;
  bool reduceMotion = false;
  bool petOverrideActive = false;
  bool autoInviteAttempted = false;
  int onboardingTabIndex = 0;
  String languageCode = 'it';
  late String activeServerUrl = defaultServerUrl;
  String deviceLabel = 'Telefono principale';
  String? statusNotice;
  String? errorNotice;

  LocalDeviceIdentity? identity;
  CreateInviteResponse? activeInvite;
  InviteStatusResponse? activeInviteStatus;
  String? activeSasCode;
  PendingJoinSession? pendingJoin;
  String? _lastKnownPeerLabel;
  bool _autoPollInFlight = false;
  String? _suppressedAutoPollToken;
  List<CachedEventEntry> events = const <CachedEventEntry>[];
  List<DeviceSummary> devices = const <DeviceSummary>[];
  SceneManifest? sceneManifest;
  SceneStateSnapshot sceneState = const SceneStateSnapshot(
    slotStates: <String, String>{'window': 'calm'},
  );
  AssetOverrideRegistry assetOverrides = const AssetOverrideRegistry();

  PlatformCapabilities capabilities = const PlatformCapabilities(
    packageName: 'com.vectevo.deep_sky',
    androidApiLevel: 35,
    versionName: '1.0.0',
    versionCode: 1,
    supportsRequestInstallPackages: false,
  );
  CompatibilityPolicy? compatibilityPolicy;
  NativePushStatus? pushStatus;
  bool pushSupportedOnServer = false;
  bool pushPromptDismissed = false;
  String? pushFeedback;
  bool pushFeedbackIsError = false;
  UpdateChannel updateChannel = UpdateChannel.stable;
  bool allowCustomUpdateTrustAnchor = false;
  ApkReleaseManifest? availableUpdate;
  double? updateDownloadProgress;
  String? updateFeedback;
  String? pendingDeepLinkInvite;

  CoupleApiClient _createApiClient(String baseUrl) {
    return CoupleApiClient(
      baseUrl: baseUrl,
      httpClient: _httpClient,
      crypto: _crypto,
      clientVersionCode: clientVersionCode,
      protocolVersion: protocolVersion,
    );
  }

  Future<void> initialize() async {
    phase = AppBootPhase.loading;
    isOffline = false;
    isDeviceRevoked = false;
    errorNotice = null;
    notifyListeners();

    await _loadHomeScene();
    await _loadCapabilities();
    await _loadClientPreferences();
    _nativeBridge.setDeepLinkListener(handleIncomingDeepLink);
    _nativeBridge.setPushWakeupListener(handleForegroundPushWakeup);
    _nativeBridge.setNotificationTapListener(handleNotificationTap);
    identity = await _repository.reconcilePendingRotation();
    activeServerUrl = identity?.serverUrl ?? defaultServerUrl;
    if (identity != null && identity!.deviceLabel.trim().isNotEmpty) {
      deviceLabel = identity!.deviceLabel;
    }

    if (identity == null || !identity!.hasCoupleRoot) {
      if (identity != null && !identity!.hasCoupleRoot) {
        await _repository.clearIdentity();
        identity = null;
      }
      if (_canQueryNativeChannels) {
        try {
          await _nativeBridge.clearWidgetData();
        } catch (_) {}
      }
      await _checkCompatibility(activeServerUrl);
      if (phase != AppBootPhase.upgradeRequired) {
        phase = AppBootPhase.unpaired;
        if (_canQueryNativeChannels) {
          final String? launchDeepLink = await _nativeBridge
              .consumePendingDeepLink();
          if (launchDeepLink != null) {
            handleIncomingDeepLink(launchDeepLink);
          }
        }
      }
      notifyListeners();
      return;
    }

    if (!identity!.pairingCompleted) {
      activeInvite = await _repository.loadPendingInvite();
      autoInviteAttempted = activeInvite != null;
      await _checkCompatibility(identity!.serverUrl);
      if (phase != AppBootPhase.upgradeRequired) {
        phase = AppBootPhase.waiting;
      }
      notifyListeners();
      return;
    }

    await _checkCompatibility(identity!.serverUrl);
    if (phase == AppBootPhase.upgradeRequired) {
      notifyListeners();
      return;
    }

    await _resolveStartupContentPack();

    phase = AppBootPhase.paired;
    await _refreshPairedState();
    await _syncPendingRotatedPushToken();
    if (_canQueryNativeChannels) {
      final String? pendingRoute = await _nativeBridge
          .consumePendingNotificationRoute();
      if (pendingRoute != null) {
        if (pendingRoute == 'drawing') {
          drawingNavigationRequestSequence++;
        } else {
          homeNavigationRequestSequence++;
        }
      }
      unawaited(refreshWidgetCapabilities());
    }
    if (!isOffline && !isDeviceRevoked) {
      unawaited(checkContentPackInBackground());
      unawaited(checkForUpdatesInBackground());
    }
    notifyListeners();
  }

  Future<void> _loadHomeScene() async {
    try {
      final String raw = await _loadAssetString(homePackManifestPath);
      final SceneManifest parsed = _manifestParser.parseJson(raw);
      _bundledManifest = parsed;
      sceneManifest = parsed;
      activePackAssetRoot = parsed.packId == 'ds2-pilot-room'
          ? pilotAssetRoot
          : homePackAssetRoot;
      activePackIsFileSystem = false;
    } catch (_) {
      try {
        final String raw = await _loadAssetString(pilotManifestPath);
        final SceneManifest parsed = _manifestParser.parseJson(raw);
        _bundledManifest = parsed;
        sceneManifest = parsed;
        activePackAssetRoot = pilotAssetRoot;
        activePackIsFileSystem = false;
      } catch (_) {
        sceneManifest = null;
      }
    }
  }

  Future<void> _resolveStartupContentPack() async {
    final SceneManifest? bundled = _bundledManifest;
    if (bundled == null) {
      return;
    }
    try {
      final SemanticVersion? serverMin = SemanticVersion.tryParse(
        compatibilityPolicy?.minPackVersion,
      );
      final ResolvedContentPack resolved = await _contentPackService
          .resolveStartupPack(
            bundledManifest: bundled,
            bundledAssetRoot: activePackAssetRoot,
            serverMinPackVersion: serverMin,
          );
      sceneManifest = resolved.manifest;
      activePackAssetRoot = resolved.assetRootPath;
      activePackIsFileSystem = resolved.isFileSystem;
      contentPackRolledBackFrom = resolved.rolledBackFromVersion;
      if (resolved.rolledBackFromVersion != null) {
        contentPackFeedback = DeepSkyStrings(languageCode)
            .settingsGraphicsRolledBack(resolved.rolledBackFromVersion!);
      }
    } catch (_) {
      // Fall back safely to bundled manifest.
    }
  }

  static String resolveSupportedLanguageCode(Locale? locale) {
    final String? lang = locale?.languageCode.toLowerCase();
    return lang == 'it' ? 'it' : 'en';
  }

  Future<void> _loadClientPreferences() async {
    try {
      updateChannel = UpdateChannel.fromStorage(
        await _keyStore.read(_updateChannelStorageKey),
      );
      pushPromptDismissed =
          (await _keyStore.read(_pushPromptDismissedStorageKey)) == 'true';
      localSceneViewState = await _localSceneStore.load();
      if (localSceneViewState.languageCode != null) {
        languageCode = localSceneViewState.languageCode!;
      } else if (_systemLocaleResolver != null) {
        languageCode = resolveSupportedLanguageCode(_systemLocaleResolver());
      } else if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        languageCode = resolveSupportedLanguageCode(
          PlatformDispatcher.instance.locale,
        );
      }
      if (_canQueryNativeChannels) {
        unawaited(_nativeBridge.setNotificationLanguage(languageCode));
        unawaited(
          _nativeBridge.setQuietHours(
            enabled: localSceneViewState.quietHoursEnabled,
            startMinutes: localSceneViewState.quietHoursStartMinutes,
            endMinutes: localSceneViewState.quietHoursEndMinutes,
          ),
        );
      }
    } catch (_) {
      // Fall back to safe defaults if preferences are unavailable.
    }
  }

  /// Parses an incoming invite deep-link (`https://.../join#...` or `deepsky://pair#...`)
  /// and pre-fills the Join flow without switching [activeServerUrl] until confirmed (`S1-APP-01`, `CA-06`).
  void handleIncomingDeepLink(String rawUri) {
    final parsed = InviteLinkCodec.parseInviteInputChecked(rawUri);
    if (parsed.inviteToken.isEmpty) {
      return;
    }
    if (phase == AppBootPhase.paired || phase == AppBootPhase.waiting) {
      return;
    }
    pendingDeepLinkInvite = rawUri.trim();
    onboardingTabIndex = 1;
    errorNotice = parsed.rejectedServerError != null
        ? DeepSkyStrings(languageCode).customServerInsecureError
        : null;
    notifyListeners();
  }

  String? takePendingDeepLinkInvite() {
    final String? value = pendingDeepLinkInvite;
    pendingDeepLinkInvite = null;
    return value;
  }

  Future<void> _loadCapabilities() async {
    try {
      final Future<PlatformCapabilities> Function() loader =
          _loadCapabilitiesOverride ?? _nativeBridge.getPlatformCapabilities;
      capabilities = await loader();
    } catch (_) {
      // Desktop / headless widget tests run without Android platform channels.
    }
  }

  Future<void> _checkCompatibility(String serverUrl) async {
    try {
      final CompatibilityPolicy policy = await _createApiClient(serverUrl)
          .fetchCompatibilityPolicy();
      compatibilityPolicy = policy;
      if (clientVersionCode < policy.minClientVersionCode ||
          protocolVersion < policy.minProtocolVersion) {
        phase = AppBootPhase.upgradeRequired;
      }
    } on ClientUpgradeRequiredException catch (ex) {
      compatibilityPolicy = CompatibilityPolicy(
        minClientVersionCode: ex.minClientVersionCode,
        minProtocolVersion: ex.minProtocolVersion,
      );
      phase = AppBootPhase.upgradeRequired;
    } catch (_) {
      // Network unreachable on boot: handled gracefully in offline fallback.
    }
  }

  Future<void> _refreshPairedState() async {
    if (identity == null) {
      return;
    }
    if (!identity!.hasCoupleRoot) {
      events = const <CachedEventEntry>[];
      sceneState = const SceneStateSnapshot(
        slotStates: <String, String>{'window': 'calm'},
      );
      return;
    }
    try {
      final SyncEventsSnapshot snap = await _repository
          .syncEventsWithOfflineFallback();
      identity = (await _repository.loadIdentity()) ?? identity;
      events = snap.events;
      isOffline = snap.isOffline;
      quarantinedEnvelopeCount = snap.quarantinedEnvelopes.length;
      if (!isOffline) {
        isDeviceRevoked = false;
      }
      if (quarantinedEnvelopeCount > 0) {
        errorNotice = DeepSkyStrings(languageCode)
            .unreadableEnvelopesNotice(quarantinedEnvelopeCount);
      }
      _recomputeSceneState();
      if (!isOffline) {
        try {
          devices = await _repository.listDevices();
          if (identity != null && identity!.memberSlot == null) {
            for (final DeviceSummary dev in devices) {
              if (dev.deviceId == identity!.deviceId &&
                  dev.memberSlot != null) {
                identity = identity!.copyWith(memberSlot: dev.memberSlot);
                await _repository.saveIdentity(identity!);
                break;
              }
            }
          }
          _recomputeSceneState();
        } on ApiRequestException catch (ex) {
          if (ex.isDeviceUnknownOrRevoked) {
            isDeviceRevoked = true;
            errorNotice = null;
            _reconcileCountdownReminders();
            unawaited(_syncWidgetProjection());
          }
        } catch (_) {
          // Non-fatal: keep cached devices list.
        }
      }
    } on ClientUpgradeRequiredException catch (ex) {
      compatibilityPolicy = CompatibilityPolicy(
        minClientVersionCode: ex.minClientVersionCode,
        minProtocolVersion: ex.minProtocolVersion,
      );
      phase = AppBootPhase.upgradeRequired;
    } on ApiRequestException catch (ex) {
      if (ex.isDeviceUnknownOrRevoked) {
        isDeviceRevoked = true;
        isOffline = false;
        errorNotice = null;
        await _loadCachedEventsBestEffort();
      } else {
        errorNotice = _friendlyErrorMessage(ex);
      }
    } catch (error) {
      errorNotice = _friendlyErrorMessage(error);
    }
  }

  Future<void> _loadCachedEventsBestEffort() async {
    try {
      events = await _repository.loadCachedEvents();
      _recomputeSceneState();
    } catch (_) {
      // Keep existing in-memory events if cache cannot be loaded, while still
      // enforcing reminder/widget wipe when the device is revoked.
      _reconcileCountdownReminders();
      unawaited(_syncWidgetProjection());
    }
  }

  Future<void> _syncPendingRotatedPushToken() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || isOffline) {
      return;
    }
    try {
      final RuntimeFirebaseConfig cfg = await PushApiClient(
        apiClient: _createApiClient(current.serverUrl),
      ).fetchRuntimeConfig();
      pushSupportedOnServer = cfg.enabled && cfg.isComplete;
    } catch (_) {
      pushSupportedOnServer = false;
    }
    if (_canQueryNativeChannels) {
      try {
        pushStatus = await _nativeBridge.getPushStatus();
        final String? rotated = await _nativeBridge.consumePendingPushToken();
        if (rotated != null && rotated.isNotEmpty) {
          await PushApiClient(apiClient: _createApiClient(current.serverUrl))
              .registerToken(identity: current, fcmToken: rotated);
          pushStatus = await _nativeBridge.getPushStatus();
        }
      } catch (_) {
        // Desktop / test mode or offline: skip quietly.
      }
    }
  }

  Map<String, String> get deviceMemberSlots {
    final Map<String, String> map = <String, String>{};
    for (final DeviceSummary dev in devices) {
      if (dev.memberSlot != null && dev.memberSlot!.isNotEmpty) {
        map[dev.deviceId] = dev.memberSlot!;
      }
    }
    return map;
  }

  void _recomputeSceneState() {
    final String deviceId = identity?.deviceId ?? '';
    final String coupleId = identity?.coupleId ?? '';
    sceneState = _sceneStateMapper.derive(
      events: events,
      localDeviceId: deviceId,
      coupleId: coupleId,
      localMemberSlot: identity?.memberSlot,
      deviceSlots: deviceMemberSlots,
      localViewState: localSceneViewState,
      isDownloadingUpdate: isDownloadingUpdate,
      nowUtc: _clockUtc(),
      nowLocal: _clockLocal(),
    );
    _reconcileCountdownReminders();
    unawaited(_syncWidgetProjection());
  }

  Future<void> _preloadCoverAndResyncWidget(EncryptedBlobRef ref) async {
    _inFlightWidgetCoverBlobId = ref.blobId;
    try {
      final Uint8List? bytes = await loadCountdownCoverBytes(ref);
      if (bytes != null && bytes.isNotEmpty) {
        await _syncWidgetProjection(force: true);
      }
    } finally {
      if (_inFlightWidgetCoverBlobId == ref.blobId) {
        _inFlightWidgetCoverBlobId = null;
      }
    }
  }

  Future<void> _syncWidgetProjection({bool force = false}) async {
    if (_isUnpairing) {
      return;
    }
    if (identity == null ||
        !identity!.hasCoupleRoot ||
        !identity!.pairingCompleted ||
        isDeviceRevoked) {
      if (isDeviceRevoked && _lastSyncedWidgetSignature != '__cleared__') {
        _lastSyncedWidgetSignature = '__cleared__';
        if (_canQueryNativeChannels) {
          await _nativeBridge.clearWidgetData();
        }
      }
      return;
    }

    // R5b-06: Only persist widget projections when at least one widget or the
    // opt-in lock-screen wallpaper is active on this device.
    final bool hasActiveWidgetSurface =
        widgetCapabilities.activeWidgetCount > 0 ||
        widgetCapabilities.lockScreenWallpaperEnabled ||
        localSceneViewState.lockScreenWallpaperEnabled;
    if (!hasActiveWidgetSurface) {
      if (_lastSyncedWidgetSignature != '__inactive__') {
        _lastSyncedWidgetSignature = '__inactive__';
      }
      return;
    }

    final bool wallpaperOnly =
        widgetCapabilities.activeWidgetCount == 0 &&
        (widgetCapabilities.lockScreenWallpaperEnabled ||
            localSceneViewState.lockScreenWallpaperEnabled);
    final SharedCountdown? active = sceneState.homeCountdown;
    final SharedDrawing? activeDrawing = sceneState.latestActiveDrawing;
    final WidgetProjection projection = WidgetProjectionMapper.build(
      paired: true,
      homeCountdown: active,
      latestActiveDrawing: activeDrawing,
      languageCode: languageCode,
      isNight: isNight,
      skyPeriod: sceneState.skyPeriod,
      discreetHomeWidgets: wallpaperOnly
          ? true
          : localSceneViewState.discreetHomeWidgets,
      showFullDetailsOnLockScreen:
          localSceneViewState.showFullDetailsOnLockScreen,
      nowUtc: _clockUtc(),
      partnerLabel: partnerDisplayLabel,
    );

    // R5b-12: Compare projection signature + cover blob presence BEFORE
    // decoding or downscaling the cover photo.
    final String? activeCoverBlobId =
        (active != null &&
            active.coverBlob != null &&
            !projection.isDiscreetOnly &&
            projection.countdown?.hasCoverThumbnail == true)
        ? active.coverBlob!.blobId
        : null;
    final String? activeDrawingKey =
        (activeDrawing != null &&
            !projection.isDiscreetOnly &&
            projection.drawing?.hasPreviewImage == true)
        ? '${activeDrawing.drawingId}_${activeDrawing.turnCount}'
        : null;
    final String preSig =
        '${projection.signature()}|coverBlob:${activeCoverBlobId ?? "none"}|'
        'drawingPreview:${activeDrawingKey ?? "none"}';
    if (!force && preSig == _lastSyncedWidgetSignature) {
      return;
    }

    Uint8List? thumbBytes;
    if (activeCoverBlobId != null) {
      final Uint8List? cachedThumb =
          _countdownCoverThumbCache[activeCoverBlobId];
      if (cachedThumb != null) {
        thumbBytes = cachedThumb;
      } else {
        final Uint8List? cachedRaw =
            _countdownCoverBytesCache[activeCoverBlobId];
        if (cachedRaw != null) {
          thumbBytes = await compute(
            WidgetProjectionMapper.downscaleCoverThumbnail,
            cachedRaw,
          );
          if (thumbBytes != null && thumbBytes.isNotEmpty) {
            _countdownCoverThumbCache[activeCoverBlobId] = thumbBytes;
          }
        } else if (_inFlightWidgetCoverBlobId != activeCoverBlobId) {
          unawaited(_preloadCoverAndResyncWidget(active!.coverBlob!));
        }
      }
    }

    if (_isUnpairing) {
      return;
    }

    Uint8List? drawingPreviewBytes;
    if (activeDrawingKey != null && activeDrawing != null) {
      drawingPreviewBytes = _drawingPreviewPngCache[activeDrawingKey];
      if (drawingPreviewBytes == null && identity != null) {
        try {
          drawingPreviewBytes =
              await DrawingLayerCompositor.buildWidgetPreviewPng(
                blobService: _getBlobService(identity!.serverUrl),
                identity: identity!,
                drawing: activeDrawing,
              );
          if (drawingPreviewBytes != null && drawingPreviewBytes.isNotEmpty) {
            _drawingPreviewPngCache[activeDrawingKey] = drawingPreviewBytes;
          }
        } catch (_) {}
      }
    }

    final String sig =
        '$preSig|thumb:${thumbBytes != null && thumbBytes.isNotEmpty}|'
        'draw:${drawingPreviewBytes != null && drawingPreviewBytes.isNotEmpty}';
    if (!force && sig == _lastSyncedWidgetSignature) {
      return;
    }
    _lastSyncedWidgetSignature = sig;
    if (_canQueryNativeChannels) {
      await _nativeBridge.syncWidgetSnapshot(
        projection,
        coverThumbnailBytes: thumbBytes,
        drawingPreviewBytes: drawingPreviewBytes,
      );
    }
  }

  /// Returns already-composited preview PNG bytes for the latest active drawing,
  /// if cached in memory (`ADR-0016`).
  Uint8List? peekActiveDrawingPreviewBytes() {
    final SharedDrawing? active = sceneState.latestActiveDrawing;
    if (active == null || active.turns.isEmpty) {
      return null;
    }
    return _drawingPreviewPngCache['${active.drawingId}_${active.turnCount}'];
  }

  /// Queries native Android widget & lock-screen capabilities (`S5b-APP-01`).
  Future<void> refreshWidgetCapabilities() async {
    if (!_canQueryNativeChannels) {
      return;
    }
    try {
      final WidgetCapabilities previous = widgetCapabilities;
      widgetCapabilities = await _nativeBridge.getWidgetCapabilities();
      if (widgetCapabilities.hasLockScreenBasePhoto &&
          lockScreenBasePhotoPreview == null) {
        lockScreenBasePhotoPreview = await _nativeBridge
            .loadLockScreenBasePhotoPreview();
      }
      final bool wasActive =
          previous.activeWidgetCount > 0 ||
          previous.lockScreenWallpaperEnabled ||
          localSceneViewState.lockScreenWallpaperEnabled;
      final bool isActive =
          widgetCapabilities.activeWidgetCount > 0 ||
          widgetCapabilities.lockScreenWallpaperEnabled ||
          localSceneViewState.lockScreenWallpaperEnabled;
      if (!wasActive && isActive) {
        unawaited(_syncWidgetProjection());
      }
      notifyListeners();
    } catch (_) {
      // Non-Android / unsupported host.
    }
  }

  Future<void> setDiscreetHomeWidgets(bool enabled) async {
    localSceneViewState = localSceneViewState.copyWith(
      discreetHomeWidgets: enabled,
    );
    await _localSceneStore.save(localSceneViewState);
    await _syncWidgetProjection(force: true);
    notifyListeners();
  }

  Future<void> setShowFullDetailsOnLockScreen(bool enabled) async {
    localSceneViewState = localSceneViewState.copyWith(
      showFullDetailsOnLockScreen: enabled,
    );
    await _localSceneStore.save(localSceneViewState);
    await _syncWidgetProjection(force: true);
    notifyListeners();
  }

  Future<void> requestPinDrawingWidget({
    CountdownWidgetVariant variant = CountdownWidgetVariant.card,
  }) async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    final bool ok = await _nativeBridge.requestPinDrawingWidget(
      variant: variant,
    );
    widgetFeedback = ok
        ? s.settingsWidgetsPinSent
        : s.settingsWidgetsPinUnsupported;
    widgetFeedbackIsError = false;
    await refreshWidgetCapabilities();
    notifyListeners();
  }

  Future<void> requestPinCountdownWidget({
    CountdownWidgetVariant variant = CountdownWidgetVariant.card,
  }) async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    final bool ok = await _nativeBridge.requestPinCountdownWidget(
      variant: variant,
    );
    widgetFeedback = ok
        ? s.settingsWidgetsPinSent
        : s.settingsWidgetsPinUnsupported;
    widgetFeedbackIsError = false;
    await refreshWidgetCapabilities();
    notifyListeners();
  }

  Future<void> setLockScreenWallpaperEnabled(bool enabled) async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    final LockScreenBackdropMode mode =
        localSceneViewState.lockScreenBackdropMode;
    if (enabled &&
        mode == LockScreenBackdropMode.photo &&
        !widgetCapabilities.hasLockScreenBasePhoto &&
        lockScreenBasePhotoPreview == null) {
      widgetFeedback = s.settingsLockPhotoMissingError;
      widgetFeedbackIsError = true;
      notifyListeners();
      return;
    }
    widgetBusy = true;
    notifyListeners();
    try {
      localSceneViewState = localSceneViewState.copyWith(
        lockScreenWallpaperEnabled: enabled,
      );
      await _localSceneStore.save(localSceneViewState);
      if (enabled) {
        await _syncWidgetProjection(force: true);
        final bool applied = await _nativeBridge.applyLockScreenWallpaper(
          enabled: true,
          backdropMode: mode,
          verticalOffsetPercent:
              localSceneViewState.lockScreenVerticalOffsetPercent,
          horizontalOffsetPercent:
              localSceneViewState.lockScreenHorizontalOffsetPercent,
          cardShape: localSceneViewState.lockScreenCardShape,
          scalePercent: localSceneViewState.lockScreenScalePercent,
          countdownEnabled: localSceneViewState.lockCountdownEnabled,
          drawingEnabled: localSceneViewState.lockDrawingEnabled,
          drawingShape: localSceneViewState.lockDrawingShape,
          drawingScalePercent: localSceneViewState.lockDrawingScalePercent,
          drawingHorizontalOffsetPercent:
              localSceneViewState.lockDrawingHorizontalOffsetPercent,
          drawingVerticalOffsetPercent:
              localSceneViewState.lockDrawingVerticalOffsetPercent,
        );
        if (!applied) {
          localSceneViewState = localSceneViewState.copyWith(
            lockScreenWallpaperEnabled: false,
          );
          await _localSceneStore.save(localSceneViewState);
          widgetFeedback = s.settingsLockWallpaperApplyError;
          widgetFeedbackIsError = true;
          await refreshWidgetCapabilities();
          return;
        }
        widgetFeedback = s.settingsLockWallpaperAppliedFeedback;
      } else {
        final bool cleared = await _nativeBridge.clearLockScreenWallpaper(
          deleteBasePhoto: false,
        );
        if (!cleared) {
          localSceneViewState = localSceneViewState.copyWith(
            lockScreenWallpaperEnabled: true,
          );
          await _localSceneStore.save(localSceneViewState);
          widgetFeedback = s.settingsLockWallpaperClearError;
          widgetFeedbackIsError = true;
          await refreshWidgetCapabilities();
          return;
        }
        await _syncWidgetProjection(force: true);
        widgetFeedback = s.settingsLockWallpaperClearedFeedback;
      }
      widgetFeedbackIsError = false;
      await refreshWidgetCapabilities();
    } finally {
      widgetBusy = false;
      notifyListeners();
    }
  }

  Future<void> setLockScreenBackdropMode(LockScreenBackdropMode mode) async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    localSceneViewState = localSceneViewState.copyWith(
      lockScreenBackdropMode: mode,
    );
    await _localSceneStore.save(localSceneViewState);
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    if (localSceneViewState.lockScreenWallpaperEnabled) {
      if (mode == LockScreenBackdropMode.photo &&
          !widgetCapabilities.hasLockScreenBasePhoto &&
          lockScreenBasePhotoPreview == null) {
        widgetFeedback = s.settingsLockPhotoMissingError;
        widgetFeedbackIsError = true;
        notifyListeners();
        return;
      }
      widgetBusy = true;
      notifyListeners();
      try {
        final bool applied = await _nativeBridge.applyLockScreenWallpaper(
          enabled: true,
          backdropMode: mode,
          verticalOffsetPercent:
              localSceneViewState.lockScreenVerticalOffsetPercent,
          horizontalOffsetPercent:
              localSceneViewState.lockScreenHorizontalOffsetPercent,
          cardShape: localSceneViewState.lockScreenCardShape,
          scalePercent: localSceneViewState.lockScreenScalePercent,
          countdownEnabled: localSceneViewState.lockCountdownEnabled,
          drawingEnabled: localSceneViewState.lockDrawingEnabled,
          drawingShape: localSceneViewState.lockDrawingShape,
          drawingScalePercent: localSceneViewState.lockDrawingScalePercent,
          drawingHorizontalOffsetPercent:
              localSceneViewState.lockDrawingHorizontalOffsetPercent,
          drawingVerticalOffsetPercent:
              localSceneViewState.lockDrawingVerticalOffsetPercent,
        );
        if (applied) {
          widgetFeedback = s.settingsLockWallpaperAppliedFeedback;
          widgetFeedbackIsError = false;
        } else {
          widgetFeedback = s.settingsLockWallpaperApplyError;
          widgetFeedbackIsError = true;
        }
        await refreshWidgetCapabilities();
      } finally {
        widgetBusy = false;
      }
    }
    notifyListeners();
  }

  Future<void> setLockScreenVerticalOffsetPercent(int percent) async {
    await updateLockScreenLayout(verticalOffsetPercent: percent);
  }

  /// Atomically updates lock-screen widget shape, 2D position, size, backdrop, and
  /// privacy detail toggle, applying the composed `FLAG_LOCK` wallpaper once (`ADR-0015`).
  Future<bool> updateLockScreenLayout({
    LockScreenBackdropMode? backdropMode,
    LockScreenCardShape? cardShape,
    int? horizontalOffsetPercent,
    int? verticalOffsetPercent,
    int? scalePercent,
    bool? showFullDetailsOnLockScreen,
    bool? enableWallpaper,
    bool? countdownEnabled,
    bool? drawingEnabled,
    LockScreenCardShape? drawingShape,
    int? drawingScalePercent,
    int? drawingHorizontalOffsetPercent,
    int? drawingVerticalOffsetPercent,
  }) async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    final LockScreenBackdropMode nextBackdrop =
        backdropMode ?? localSceneViewState.lockScreenBackdropMode;
    final bool nextEnabled =
        enableWallpaper ?? localSceneViewState.lockScreenWallpaperEnabled;
    if (nextEnabled &&
        nextBackdrop == LockScreenBackdropMode.photo &&
        !widgetCapabilities.hasLockScreenBasePhoto &&
        lockScreenBasePhotoPreview == null) {
      widgetFeedback = s.settingsLockPhotoMissingError;
      widgetFeedbackIsError = true;
      notifyListeners();
      return false;
    }

    final bool detailsChanged =
        showFullDetailsOnLockScreen != null &&
        showFullDetailsOnLockScreen !=
            localSceneViewState.showFullDetailsOnLockScreen;

    localSceneViewState = localSceneViewState.copyWith(
      lockScreenWallpaperEnabled: nextEnabled,
      lockScreenBackdropMode: nextBackdrop,
      lockScreenCardShape: cardShape ?? localSceneViewState.lockScreenCardShape,
      lockScreenHorizontalOffsetPercent:
          horizontalOffsetPercent ??
          localSceneViewState.lockScreenHorizontalOffsetPercent,
      lockScreenVerticalOffsetPercent:
          verticalOffsetPercent ??
          localSceneViewState.lockScreenVerticalOffsetPercent,
      lockScreenScalePercent:
          scalePercent ?? localSceneViewState.lockScreenScalePercent,
      showFullDetailsOnLockScreen:
          showFullDetailsOnLockScreen ??
          localSceneViewState.showFullDetailsOnLockScreen,
      lockCountdownEnabled:
          countdownEnabled ?? localSceneViewState.lockCountdownEnabled,
      lockDrawingEnabled:
          drawingEnabled ?? localSceneViewState.lockDrawingEnabled,
      lockDrawingShape: drawingShape ?? localSceneViewState.lockDrawingShape,
      lockDrawingScalePercent:
          drawingScalePercent ?? localSceneViewState.lockDrawingScalePercent,
      lockDrawingHorizontalOffsetPercent:
          drawingHorizontalOffsetPercent ??
          localSceneViewState.lockDrawingHorizontalOffsetPercent,
      lockDrawingVerticalOffsetPercent:
          drawingVerticalOffsetPercent ??
          localSceneViewState.lockDrawingVerticalOffsetPercent,
    );
    await _localSceneStore.save(localSceneViewState);

    if (detailsChanged || nextEnabled) {
      await _syncWidgetProjection(force: true);
    }

    if (nextEnabled) {
      widgetBusy = true;
      notifyListeners();
      try {
        final bool applied = await _nativeBridge.applyLockScreenWallpaper(
          enabled: true,
          backdropMode: localSceneViewState.lockScreenBackdropMode,
          verticalOffsetPercent:
              localSceneViewState.lockScreenVerticalOffsetPercent,
          horizontalOffsetPercent:
              localSceneViewState.lockScreenHorizontalOffsetPercent,
          cardShape: localSceneViewState.lockScreenCardShape,
          scalePercent: localSceneViewState.lockScreenScalePercent,
          countdownEnabled: localSceneViewState.lockCountdownEnabled,
          drawingEnabled: localSceneViewState.lockDrawingEnabled,
          drawingShape: localSceneViewState.lockDrawingShape,
          drawingScalePercent: localSceneViewState.lockDrawingScalePercent,
          drawingHorizontalOffsetPercent:
              localSceneViewState.lockDrawingHorizontalOffsetPercent,
          drawingVerticalOffsetPercent:
              localSceneViewState.lockDrawingVerticalOffsetPercent,
        );
        if (!applied) {
          widgetFeedback = s.settingsLockWallpaperApplyError;
          widgetFeedbackIsError = true;
          await refreshWidgetCapabilities();
          return false;
        }
        widgetFeedback = s.settingsLockWallpaperAppliedFeedback;
        widgetFeedbackIsError = false;
        await refreshWidgetCapabilities();
      } finally {
        widgetBusy = false;
      }
    } else {
      widgetFeedback = s.settingsLockLayoutSavedFeedback;
      widgetFeedbackIsError = false;
    }
    notifyListeners();
    return true;
  }

  Future<void> pickLockScreenBasePhoto() async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    widgetBusy = true;
    notifyListeners();
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    try {
      final Uint8List? preview = await _nativeBridge.pickLockScreenBasePhoto();
      if (preview == null || preview.isEmpty) {
        return;
      }
      lockScreenBasePhotoPreview = preview;
      localSceneViewState = localSceneViewState.copyWith(
        lockScreenBackdropMode: LockScreenBackdropMode.photo,
      );
      await _localSceneStore.save(localSceneViewState);
      if (localSceneViewState.lockScreenWallpaperEnabled) {
        await _nativeBridge.applyLockScreenWallpaper(
          enabled: true,
          backdropMode: LockScreenBackdropMode.photo,
          verticalOffsetPercent:
              localSceneViewState.lockScreenVerticalOffsetPercent,
          horizontalOffsetPercent:
              localSceneViewState.lockScreenHorizontalOffsetPercent,
          cardShape: localSceneViewState.lockScreenCardShape,
          scalePercent: localSceneViewState.lockScreenScalePercent,
          countdownEnabled: localSceneViewState.lockCountdownEnabled,
          drawingEnabled: localSceneViewState.lockDrawingEnabled,
          drawingShape: localSceneViewState.lockDrawingShape,
          drawingScalePercent: localSceneViewState.lockDrawingScalePercent,
          drawingHorizontalOffsetPercent:
              localSceneViewState.lockDrawingHorizontalOffsetPercent,
          drawingVerticalOffsetPercent:
              localSceneViewState.lockDrawingVerticalOffsetPercent,
        );
      }
      widgetFeedback = s.settingsLockPhotoReadyFeedback;
      widgetFeedbackIsError = false;
      await refreshWidgetCapabilities();
    } catch (_) {
      widgetFeedback = s.countdownPhotoInvalidError;
      widgetFeedbackIsError = true;
    } finally {
      widgetBusy = false;
      notifyListeners();
    }
  }

  Future<void> clearLockScreenWallpaper({bool deleteBasePhoto = false}) async {
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    widgetBusy = true;
    notifyListeners();
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    try {
      final bool cleared = await _nativeBridge.clearLockScreenWallpaper(
        deleteBasePhoto: deleteBasePhoto,
      );
      if (!cleared) {
        widgetFeedback = s.settingsLockWallpaperClearError;
        widgetFeedbackIsError = true;
        await refreshWidgetCapabilities();
        return;
      }
      localSceneViewState = localSceneViewState.copyWith(
        lockScreenWallpaperEnabled: false,
      );
      await _localSceneStore.save(localSceneViewState);
      if (deleteBasePhoto) {
        lockScreenBasePhotoPreview = null;
      }
      widgetFeedback = s.settingsLockWallpaperClearedFeedback;
      widgetFeedbackIsError = false;
      await refreshWidgetCapabilities();
    } finally {
      widgetBusy = false;
      notifyListeners();
    }
  }

  void _reconcileCountdownReminders() {
    if (identity == null || isDeviceRevoked) {
      if (isDeviceRevoked && _lastSyncedRemindersSignature != '__cleared__') {
        _lastSyncedRemindersSignature = '__cleared__';
        if (_canQueryNativeChannels) {
          unawaited(_nativeBridge.clearCountdownReminders());
        }
        unawaited(_clearBlobCacheDirectory());
        _countdownCoverBytesCache.clear();
        _countdownCoverThumbCache.clear();
      }
      return;
    }
    final List<CountdownReminderSpec> specs = buildCountdownReminders(
      sceneState.countdowns,
      nowUtc: _clockUtc(),
    );
    final String signature = specs
        .map((CountdownReminderSpec s) => '${s.id}@${s.triggerAtEpochMs}')
        .join(',');
    if (signature == _lastSyncedRemindersSignature) {
      return;
    }
    _lastSyncedRemindersSignature = signature;
    if (_canQueryNativeChannels) {
      unawaited(_nativeBridge.syncCountdownReminders(specs));
    }
  }

  /// Recomputes the local sky band, today's mood state, and active Countdown
  /// ticker across minutes, midnight, or timezone changes (`S2-CTR-02`, `S4-APP-01`, `S5-APP-01`).
  void refreshLocalSkyPeriod() {
    final SkyPeriod prevPeriod = sceneState.skyPeriod;
    final prevMyMood = sceneState.myTodayMood;
    final prevPartnerMood = sceneState.partnerTodayMood;
    final SharedCountdown? prevHomeCountdown = sceneState.homeCountdown;
    final bool prevCelebratory = sceneState.homeCountdownCelebratory;
    _recomputeSceneState();
    _checkWindowsLocalRemindersAndSync();
    if (sceneState.skyPeriod != prevPeriod ||
        sceneState.myTodayMood != prevMyMood ||
        sceneState.partnerTodayMood != prevPartnerMood ||
        sceneState.homeCountdown != prevHomeCountdown ||
        sceneState.homeCountdownCelebratory != prevCelebratory ||
        sceneState.homeCountdown != null) {
      notifyListeners();
    }
  }

  void _checkWindowsLocalRemindersAndSync() {
    if (kIsWeb || !Platform.isWindows || identity == null || isDeviceRevoked) {
      return;
    }
    if (localSceneViewState.isQuietHoursActiveAt(_clockLocal())) {
      return;
    }
    final DateTime nowUtc = _clockUtc();
    final int nowMs = nowUtc.millisecondsSinceEpoch;
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    for (final SharedCountdown c in sceneState.countdowns) {
      final int dayBeforeMs = c.targetAtUtc
          .subtract(const Duration(hours: 24))
          .millisecondsSinceEpoch;
      final int eventMs = c.targetAtUtc.millisecondsSinceEpoch;
      final String dayId = '${c.countdownId}:day_before';
      final String eventId = '${c.countdownId}:event_time';
      if (nowMs >= dayBeforeMs &&
          nowMs - dayBeforeMs <= 120000 &&
          _firedDesktopReminderIds.add(dayId)) {
        unawaited(
          _nativeBridge.showLocalNotification(
            title: s.appTitle,
            body: s.countdownReminderDayBefore,
          ),
        );
      }
      if (nowMs >= eventMs &&
          nowMs - eventMs <= 120000 &&
          _firedDesktopReminderIds.add(eventId)) {
        unawaited(
          _nativeBridge.showLocalNotification(
            title: s.appTitle,
            body: s.countdownReminderEventTime,
          ),
        );
      }
    }
    // Check for newly synced partner events on Windows while running.
    if (events.isNotEmpty) {
      int latestPartnerSeq = _lastDesktopNotifiedPartnerSeq ?? 0;
      CachedEventEntry? newestPartnerEvent;
      for (final CachedEventEntry entry in events) {
        final int seq = entry.seq ?? 0;
        if (seq <= latestPartnerSeq) continue;
        final bool isMine = SceneStateMapper.isEntryAuthoredByLocalUser(
          entry: entry,
          localDeviceId: identity?.deviceId,
          localMemberSlot: identity?.memberSlot,
          deviceSlots: deviceMemberSlots,
        );
        if (!isMine &&
            (entry.payload.eventType == 'thinking_of_you' ||
                entry.payload.eventType == 'mood_of_the_day' ||
                entry.payload.eventType == 'countdown_upsert')) {
          latestPartnerSeq = seq;
          if (entry.payload.eventType != 'countdown_upsert' ||
              _shouldNotifyWindowsForCountdownUpsert(entry)) {
            newestPartnerEvent = entry;
          }
        }
      }
      if (_lastDesktopNotifiedPartnerSeq != null &&
          newestPartnerEvent != null) {
        final String body =
            newestPartnerEvent.payload.eventType == 'thinking_of_you'
            ? s.windowsNotifThinkingOfYou
            : s.windowsNotifNewMoment;
        unawaited(
          _nativeBridge.showLocalNotification(title: s.appTitle, body: body),
        );
      }
      _lastDesktopNotifiedPartnerSeq = latestPartnerSeq;
    }
  }

  bool _shouldNotifyWindowsForCountdownUpsert(CachedEventEntry entry) {
    final Object? rawId = entry.payload.body['countdownId'];
    if (rawId is! String || rawId.trim().isEmpty) {
      return false;
    }
    final String countdownId = rawId.trim();
    final int entrySeq = entry.seq ?? 0;
    CachedEventEntry? previous;
    for (final CachedEventEntry candidate in events) {
      if (identical(candidate, entry)) continue;
      final String type = candidate.payload.eventType;
      if (type != 'countdown_upsert' && type != 'countdown_delete') continue;
      final Object? candId = candidate.payload.body['countdownId'];
      if (candId is! String || candId.trim() != countdownId) continue;
      final int candSeq = candidate.seq ?? 0;
      if (candSeq >= entrySeq) continue;
      if (previous == null || candSeq > (previous.seq ?? 0)) {
        previous = candidate;
      }
    }
    if (previous == null || previous.payload.eventType == 'countdown_delete') {
      return true;
    }
    final Map<String, Object?> curr = entry.payload.body;
    final Map<String, Object?> prev = previous.payload.body;
    String? coverBlobId(Map<String, Object?> body) {
      final Object? raw = body['coverBlob'];
      if (raw is Map && raw['blobId'] is String) {
        return raw['blobId'] as String;
      }
      return null;
    }

    return curr['title'] != prev['title'] ||
        curr['emoji'] != prev['emoji'] ||
        curr['location'] != prev['location'] ||
        curr['targetAtUtc'] != prev['targetAtUtc'] ||
        coverBlobId(curr) != coverBlobId(prev);
  }

  Future<void> setSkyPreference(SkyTimePreference pref) async {
    localSceneViewState = localSceneViewState.copyWith(skyPreference: pref);
    await _localSceneStore.save(localSceneViewState);
    if (pref == SkyTimePreference.day) {
      isNight = false;
    } else if (pref == SkyTimePreference.night) {
      isNight = true;
    }
    _recomputeSceneState();
    notifyListeners();
  }

  void dismissThoughtSentBanner() {
    if (!showThoughtSentBanner) {
      return;
    }
    showThoughtSentBanner = false;
    lastSentThoughtNote = null;
    notifyListeners();
  }

  /// Marks the latest partner thought as seen strictly on this device (`P-07`, `S-05`).
  Future<void> markLatestPartnerThoughtSeen() async {
    final CachedEventEntry? unseen = sceneState.unseenPartnerThought;
    if (unseen == null) {
      return;
    }
    await _markPartnerThoughtSeen(unseen);
  }

  Future<void> _markPartnerThoughtSeen(CachedEventEntry unseen) async {
    final int nextSeq =
        unseen.seq != null && unseen.seq! > localSceneViewState.lastSeenEventSeq
        ? unseen.seq!
        : localSceneViewState.lastSeenEventSeq;
    localSceneViewState = localSceneViewState.copyWith(
      lastSeenEventSeq: nextSeq,
      lastSeenThoughtEnvelopeId: unseen.envelopeId,
    );
    await _localSceneStore.save(localSceneViewState);
    _recomputeSceneState();
    notifyListeners();
  }

  /// Sends a reciprocal "Ti penso" gesture (with optional short note) and marks
  /// the incoming partner thought as seen locally (`F-03`, `S2-APP-03`).
  Future<void> replyToPartnerThought({String? note}) async {
    final CachedEventEntry? unseen = sceneState.unseenPartnerThought;
    await sendThinkingOfYou(note: note);
    if (errorNotice == null && unseen != null) {
      await _markPartnerThoughtSeen(unseen);
    }
  }

  /// Resets `packBootAttempts` once the first frame that exercises (or deliberately
  /// bypasses) the scene has rendered: Home, or a paired pre-Home page such as space/recovery
  /// setup that never draws the pack, so those boots are not counted as failures (`S2-APP-02`).
  Future<void> markHomeBootSucceeded() =>
      _contentPackService.markHomeBootSucceeded();

  /// Silently checks for signed graphics updates on unmetered networks and stages
  /// them for the next launch (`S2-APP-02`).
  Future<void>? _bgPackCheckFuture;
  DateTime? _lastSilentSyncUtc;
  bool _silentSyncInFlight = false;
  int _secureScreenRefCount = 0;

  /// Reference-counted `FLAG_SECURE` acquisition (`AU-24`) so popping a nested
  /// sensitive page never disables screen protection while another sensitive
  /// page remains visible underneath.
  Future<void> acquireSecureScreen() async {
    _secureScreenRefCount++;
    if (_secureScreenRefCount == 1) {
      await _nativeBridge.setSecureScreen(true);
    }
  }

  Future<void> releaseSecureScreen() async {
    if (_secureScreenRefCount <= 0) {
      _secureScreenRefCount = 0;
      return;
    }
    _secureScreenRefCount--;
    if (_secureScreenRefCount == 0) {
      await _nativeBridge.setSecureScreen(false);
    }
  }

  /// Minimum spacing between silent resume syncs (`force == false`).
  static const Duration silentSyncMinInterval = Duration(seconds: 10);

  /// Minimum spacing that still applies to forced syncs (`R34-I3`).
  static const Duration silentSyncForcedMinInterval = Duration(seconds: 3);

  /// Throttled silent sync triggered on app resume or foreground push wakeup (`AU-18`).
  Future<void> syncOnResumeSilently({bool force = false}) async {
    if (phase != AppBootPhase.paired ||
        identity == null ||
        !identity!.hasCoupleRoot ||
        busy ||
        isDeviceRevoked ||
        _silentSyncInFlight) {
      return;
    }
    final DateTime now = _clockUtc();
    // R34-I3: even forced syncs keep a short floor so repeated intents cannot hammer the server.
    final Duration minInterval = force
        ? silentSyncForcedMinInterval
        : silentSyncMinInterval;
    if (_lastSilentSyncUtc != null &&
        now.difference(_lastSilentSyncUtc!) < minInterval) {
      return;
    }
    _silentSyncInFlight = true;
    _lastSilentSyncUtc = now;
    try {
      await _refreshPairedState();
      notifyListeners();
    } catch (_) {
      // Silent resume sync never surfaces intrusive errors.
    } finally {
      _silentSyncInFlight = false;
    }
  }

  /// Handles a foreground FCM data-only wakeup forwarded by Android (`AU-18`).
  void handleForegroundPushWakeup(String l10nKey) {
    unawaited(refreshPushStatus());
    if (l10nKey == 'wakeup.pairing_request') {
      unawaited(pollActiveInviteSilently());
    } else {
      unawaited(syncOnResumeSilently(force: true));
    }
  }

  /// Handles tapping an Android notification (`S3-AND-01`, `S3-APP-02`):
  /// requests navigating back to Home and triggers a silent sync.
  void handleNotificationTap(String route) {
    final String normalized = route.trim().toLowerCase();
    if (normalized.isEmpty) {
      return;
    }
    if (normalized == 'drawing') {
      drawingNavigationRequestSequence++;
    } else {
      homeNavigationRequestSequence++;
    }
    notifyListeners();
    unawaited(syncOnResumeSilently(force: true));
  }

  Future<void> checkContentPackInBackground() {
    if (_bgPackCheckFuture != null) {
      return _bgPackCheckFuture!;
    }
    final Future<void> run = _runBackgroundContentPackCheck();
    _bgPackCheckFuture = run.whenComplete(() {
      if (identical(_bgPackCheckFuture, run)) {
        _bgPackCheckFuture = null;
      }
    });
    return _bgPackCheckFuture!;
  }

  Future<void> _runBackgroundContentPackCheck() async {
    final LocalDeviceIdentity? current = identity;
    final SceneManifest? bundled = _bundledManifest;
    final SceneManifest? active = sceneManifest;
    if (current == null || bundled == null || active == null) {
      return;
    }
    try {
      final ContentPackUpdateResult res = await _contentPackService
          .syncFromServer(
            serverBaseUrl: current.serverUrl,
            bundledPackVersion: SemanticVersion.parse(bundled.packVersion),
            currentActivePackVersion: SemanticVersion.parse(active.packVersion),
            expectedPackId: bundled.packId, // IR-01
            serverMinPackVersion: SemanticVersion.tryParse(
              compatibilityPolicy?.minPackVersion,
            ),
            manualForce: false,
            onDownloadStateChanged: (bool downloading) {
              if (_backgroundContentPackDownloading == downloading) {
                return;
              }
              _backgroundContentPackDownloading = downloading;
              _recomputeSceneState();
              notifyListeners();
            },
          );
      if (res.status == ContentPackUpdateStatus.stagedForNextBoot &&
          res.packVersion != null) {
        contentPackFeedback = DeepSkyStrings(languageCode)
            .settingsGraphicsStagedNextLaunch(res.packVersion!);
        notifyListeners();
      }
    } catch (_) {
      // Silent background sync never surfaces intrusive errors.
    }
  }

  /// Forces an immediate file-by-file content pack download (even on metered networks),
  /// evicts previous textures from `imageCache`, and hot-reloads the Home scene (`S2-D09`, `S2-APP-02`).
  Future<void> forceUpdateContentPack() async {
    final LocalDeviceIdentity? current = identity;
    final SceneManifest? bundled = _bundledManifest;
    final SceneManifest? active = sceneManifest;
    if (current == null || bundled == null || active == null) {
      return;
    }
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    contentPackUpdating = true;
    contentPackFeedback = null;
    _recomputeSceneState();
    notifyListeners();
    try {
      // AU-07: Join any in-flight startup check before running a manual sync.
      final Future<void>? inFlightBg = _bgPackCheckFuture;
      if (inFlightBg != null) {
        try {
          await inFlightBg;
        } catch (_) {}
      }
      final ContentPackUpdateResult res = await _contentPackService
          .syncFromServer(
            serverBaseUrl: current.serverUrl,
            bundledPackVersion: SemanticVersion.parse(bundled.packVersion),
            currentActivePackVersion: SemanticVersion.parse(active.packVersion),
            expectedPackId: bundled.packId, // IR-01
            serverMinPackVersion: SemanticVersion.tryParse(
              compatibilityPolicy?.minPackVersion,
            ),
            manualForce: true,
          );
      switch (res.status) {
        case ContentPackUpdateStatus.activatedHotReload:
          final ResolvedContentPack? nextPack = res.resolvedPack;
          if (nextPack != null) {
            // Cached providers are wrapped in ResizeImage with size-dependent keys,
            // so dropping the whole cache (and live images) is the reliable eviction.
            PaintingBinding.instance.imageCache
              ..clear()
              ..clearLiveImages();
            sceneManifest = nextPack.manifest;
            activePackAssetRoot = nextPack.assetRootPath;
            activePackIsFileSystem = nextPack.isFileSystem;
            contentPackFeedback = s.settingsGraphicsUpdatedHotReload(
              nextPack.packVersion,
            );
          }
        case ContentPackUpdateStatus.upToDate:
        case ContentPackUpdateStatus.notModified304:
          contentPackFeedback = s.settingsGraphicsUpToDate;
        case ContentPackUpdateStatus.unavailable:
          contentPackFeedback = s.settingsGraphicsUnavailable;
        case ContentPackUpdateStatus.stagedForNextBoot:
          contentPackFeedback = s.settingsGraphicsStagedNextLaunch(
            res.packVersion ?? activePackVersion,
          );
        case ContentPackUpdateStatus.skippedMeteredNetwork:
          contentPackFeedback = s.settingsGraphicsUpToDate;
      }
    } on ContentPackException catch (ex) {
      contentPackFeedback = ex.localizedMessage(languageCode);
    } catch (error) {
      contentPackFeedback = _friendlyErrorMessage(error);
    } finally {
      contentPackUpdating = false;
      _recomputeSceneState();
      notifyListeners();
    }
  }

  bool get isCustomServer =>
      InviteLinkCodec.displayHost(activeServerUrl).toLowerCase() !=
      InviteLinkCodec.displayHost(defaultServerUrl).toLowerCase();

  bool get needsCodeVerification =>
      (phase == AppBootPhase.unpaired || phase == AppBootPhase.waiting) &&
      (pendingJoin != null || activeSasCode != null);

  bool get needsSpaceSetup =>
      phase == AppBootPhase.paired &&
      identity != null &&
      !identity!.nameSetupCompleted &&
      !isDeviceRevoked;

  bool get needsRecoveryKeySetup =>
      phase == AppBootPhase.paired &&
      identity != null &&
      identity!.nameSetupCompleted &&
      !identity!.recoverySavedConfirmed &&
      identity!.recoverySeed != null &&
      !isDeviceRevoked;

  bool get shouldShowPushOptInPrompt =>
      phase == AppBootPhase.paired &&
      !needsSpaceSetup &&
      !needsRecoveryKeySetup &&
      !isOffline &&
      !isDeviceRevoked &&
      !pushPromptDismissed &&
      pushSupportedOnServer &&
      (pushStatus == null || !pushStatus!.firebaseInitialized);

  bool get needsMemberSlotFallback =>
      phase == AppBootPhase.paired &&
      identity != null &&
      identity!.memberSlot == null &&
      devices.any((DeviceSummary d) => d.memberSlot != null);

  /// Whether the in-app "This phone belongs to ..." correction row may be shown (`R34-02`):
  /// paired, slot already known, not revoked, and this device approved on the server.
  bool get canCorrectOwnMemberSlot {
    final LocalDeviceIdentity? id = identity;
    if (phase != AppBootPhase.paired ||
        id == null ||
        id.memberSlot == null ||
        isDeviceRevoked) {
      return false;
    }
    for (final DeviceSummary d in devices) {
      if (d.deviceId == id.deviceId) {
        return d.approved && d.revokedAt == null;
      }
    }
    return true;
  }

  static bool _isPlaceholderDeviceLabel(String raw) {
    final String lower = raw.trim().toLowerCase();
    return lower.isEmpty ||
        lower == 'telefono principale' ||
        lower == 'primary phone' ||
        lower == 'android device';
  }

  /// Person-facing name for [slot]: the label of another non-revoked device holding that slot
  /// (so a wrong choice stays visible), falling back to this phone's own label for its own slot.
  /// Empty when unknown (`R34-02`).
  String slotDisplayLabel(String slot) {
    final LocalDeviceIdentity? id = identity;
    for (final DeviceSummary dev in devices) {
      if (dev.deviceId != id?.deviceId &&
          dev.memberSlot == slot &&
          dev.revokedAt == null &&
          !_isPlaceholderDeviceLabel(dev.label)) {
        return dev.label.trim();
      }
    }
    if (id != null &&
        id.memberSlot == slot &&
        !_isPlaceholderDeviceLabel(id.deviceLabel)) {
      return id.deviceLabel.trim();
    }
    return '';
  }

  /// Label of another non-revoked device that already holds [slot] when it differs from
  /// [enteredName] (the name typed or currently set on this phone); `null` when there is
  /// nothing to warn about (`R34-02`).
  String? slotConflictLabel(String slot, String enteredName) {
    final String entered = enteredName.trim().toLowerCase();
    if (entered.isEmpty) {
      return null;
    }
    final String? myId = identity?.deviceId;
    for (final DeviceSummary dev in devices) {
      if (dev.deviceId == myId ||
          dev.memberSlot != slot ||
          dev.revokedAt != null ||
          _isPlaceholderDeviceLabel(dev.label)) {
        continue;
      }
      if (dev.label.trim().toLowerCase() != entered) {
        return dev.label.trim();
      }
    }
    return null;
  }

  String? get partnerDisplayLabel {
    final String? myId = identity?.deviceId;
    final String? mySlot = identity?.memberSlot;
    if (mySlot != null) {
      for (final DeviceSummary dev in devices) {
        if (dev.revokedAt == null &&
            dev.memberSlot != null &&
            dev.memberSlot != mySlot &&
            dev.label.trim().isNotEmpty) {
          return dev.label.trim();
        }
      }
    }
    for (final DeviceSummary dev in devices) {
      if (dev.deviceId != myId &&
          dev.revokedAt == null &&
          dev.label.trim().isNotEmpty) {
        return dev.label.trim();
      }
    }
    final String? fallback =
        _lastKnownPeerLabel ??
        pendingJoin?.peerLabel ??
        activeInviteStatus?.acceptedLabel;
    if (fallback != null && fallback.trim().isNotEmpty) {
      return fallback.trim();
    }
    return null;
  }

  String? get activeInviteUri {
    final CreateInviteResponse? invite = activeInvite;
    if (invite == null) {
      return null;
    }
    return InviteLinkCodec.buildInviteUri(
      serverUrl: activeServerUrl,
      inviteToken: invite.inviteToken,
      sasSecret: invite.sasSecret,
      defaultServerUrl: defaultServerUrl,
    );
  }

  String? get activeInviteDisplayLink {
    final CreateInviteResponse? invite = activeInvite;
    if (invite == null) {
      return null;
    }
    return InviteLinkCodec.formatCompactDisplayLink(
      serverUrl: activeServerUrl,
      inviteToken: invite.inviteToken,
      sasSecret: invite.sasSecret,
      defaultServerUrl: defaultServerUrl,
    );
  }

  String? get activeInviteManualCode {
    final CreateInviteResponse? invite = activeInvite;
    if (invite == null) {
      return null;
    }
    return InviteLinkCodec.formatManualPairingCode(
      inviteToken: invite.inviteToken,
      sasSecret: invite.sasSecret,
    );
  }

  Future<void> ensureInitialInvite() async {
    if (activeInvite != null ||
        busy ||
        autoInviteAttempted ||
        phase == AppBootPhase.paired ||
        phase == AppBootPhase.upgradeRequired) {
      return;
    }
    autoInviteAttempted = true;
    if (identity != null &&
        identity!.hasCoupleRoot &&
        !identity!.pairingCompleted &&
        identity!.serverUrl == activeServerUrl) {
      await regenerateInitialInvite();
    } else {
      await createInitialInvite(
        serverUrl: activeServerUrl,
        deviceLabel: deviceLabel,
      );
    }
  }

  Future<void> retryInitialInvite() async {
    autoInviteAttempted = false;
    await ensureInitialInvite();
  }

  Future<void> createInitialInvite({
    required String serverUrl,
    required String deviceLabel,
  }) => _runGuarded(() async {
    final String cleanServer = serverUrl.trim();
    final String cleanLabel = deviceLabel.trim().isEmpty
        ? DeepSkyStrings(languageCode).defaultDeviceLabel
        : deviceLabel.trim();
    final result = await _repository.createInitialInvite(
      serverUrl: cleanServer,
      deviceLabel: cleanLabel,
    );
    activeServerUrl = cleanServer;
    this.deviceLabel = cleanLabel;
    identity = result.identity;
    _suppressedAutoPollToken = null;
    activeInvite = result.invite;
    activeInviteStatus = null;
    activeSasCode = null;
    phase = AppBootPhase.waiting;
  });

  Future<void> regenerateInitialInvite() => _runGuarded(() async {
    _suppressedAutoPollToken = null;
    final LocalDeviceIdentity? current = identity;
    if (current != null &&
        current.hasCoupleRoot &&
        !current.pairingCompleted &&
        current.serverUrl == activeServerUrl) {
      activeInvite = await _repository.createEnrollmentInvite();
      activeInviteStatus = null;
      activeSasCode = null;
      phase = AppBootPhase.waiting;
      return;
    }
    final String cleanLabel = deviceLabel.trim().isEmpty
        ? DeepSkyStrings(languageCode).defaultDeviceLabel
        : deviceLabel.trim();
    final result = await _repository.createInitialInvite(
      serverUrl: activeServerUrl,
      deviceLabel: cleanLabel,
    );
    identity = result.identity;
    activeInvite = result.invite;
    activeInviteStatus = null;
    activeSasCode = null;
    phase = AppBootPhase.waiting;
  });

  Future<void> updateServerUrl(
    String rawServerAddress, {
    bool createInvite = true,
  }) => _runGuarded(() async {
    final String normalized = InviteLinkCodec.normalizeServerUrl(
      rawServerAddress,
    );
    final bool serverChanged = normalized != activeServerUrl;
    activeServerUrl = normalized;

    if (serverChanged && identity != null && !identity!.pairingCompleted) {
      await _repository.clearIdentity();
      await _repository.clearPendingInvite();
      identity = null;
      _suppressedAutoPollToken = null;
      activeInvite = null;
      activeInviteStatus = null;
      activeSasCode = null;
      phase = AppBootPhase.unpaired;
    }

    if (!createInvite) {
      autoInviteAttempted = false;
      return;
    }

    autoInviteAttempted = true;
    final String cleanLabel = deviceLabel.trim().isEmpty
        ? DeepSkyStrings(languageCode).defaultDeviceLabel
        : deviceLabel.trim();
    final result = await _repository.createInitialInvite(
      serverUrl: activeServerUrl,
      deviceLabel: cleanLabel,
    );
    identity = result.identity;
    _suppressedAutoPollToken = null;
    activeInvite = result.invite;
    activeInviteStatus = null;
    activeSasCode = null;
    phase = AppBootPhase.waiting;
  });

  Future<void> resetToOfficialServer({bool createInvite = true}) =>
      updateServerUrl(defaultServerUrl, createInvite: createInvite);

  Future<void> shareActiveInvite({
    required String messagePrefix,
    required String copiedFallbackNotice,
  }) async {
    final String? uri = activeInviteUri;
    if (uri == null) {
      return;
    }
    final bool launched = await _nativeBridge.shareText(
      text: '$messagePrefix $uri',
      subject: 'Deep Sky',
    );
    if (!launched) {
      await copySensitiveText(uri);
      statusNotice = copiedFallbackNotice;
      notifyListeners();
    }
  }

  Future<String?> scanQrCode({
    required String title,
    required String hint,
    required String cancelLabel,
  }) async {
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    try {
      final String? payload = await _nativeBridge.scanQrCode(
        title: title,
        hint: hint,
        cancelLabel: cancelLabel,
      );
      return payload;
    } on PlatformException catch (ex) {
      if (ex.code == 'camera_permission_denied') {
        errorNotice = s.cameraPermissionDeniedNotice;
      } else {
        errorNotice = s.cameraUnavailableNotice;
      }
      notifyListeners();
      return null;
    }
  }

  Future<void> pollActiveInvite() => _runGuarded(() async {
    final CreateInviteResponse? invite = activeInvite;
    if (invite == null) {
      return;
    }
    _suppressedAutoPollToken = null;
    final result = await _repository.checkInviteAndSas(
      invite.inviteToken,
      sasSecret: invite.sasSecret,
    );
    activeInviteStatus = result.status;
    activeSasCode = result.sasCode;
    if (result.status.accepted && result.sasCode != null) {
      statusNotice = languageCode == 'it'
          ? 'Dispositivo collegato! Confronta il codice SAS e conferma.'
          : 'Device connected! Compare the SAS code and confirm.';
    } else {
      statusNotice = languageCode == 'it'
          ? 'Nessun nuovo dispositivo collegato ancora. Riprova dopo che ha inserito il codice.'
          : 'No device has joined yet. Try again after it enters the code.';
    }
  });

  /// Silently checks whether the active invite was accepted so the inviting
  /// device advances automatically to SAS verification without manual polling.
  Future<void> pollActiveInviteSilently() async {
    if (busy || _autoPollInFlight) {
      return;
    }
    final CreateInviteResponse? invite = activeInvite;
    final LocalDeviceIdentity? currentIdentity = identity;
    if (invite == null ||
        activeSasCode != null ||
        currentIdentity == null ||
        !currentIdentity.hasCoupleRoot ||
        phase == AppBootPhase.unpaired ||
        phase == AppBootPhase.upgradeRequired ||
        isDeviceRevoked) {
      return;
    }
    if (invite.inviteToken == _suppressedAutoPollToken) {
      return;
    }
    if (!invite.expiresAt.toUtc().isAfter(DateTime.now().toUtc())) {
      notifyListeners();
      return;
    }

    _autoPollInFlight = true;
    final String polledToken = invite.inviteToken;
    try {
      final result = await _repository.checkInviteAndSas(
        polledToken,
        sasSecret: invite.sasSecret,
      );
      if (activeInvite?.inviteToken != polledToken ||
          activeSasCode != null ||
          phase == AppBootPhase.upgradeRequired ||
          isDeviceRevoked) {
        return;
      }
      if (result.status.accepted && result.sasCode != null) {
        activeInviteStatus = result.status;
        activeSasCode = result.sasCode;
        errorNotice = null;
        statusNotice = languageCode == 'it'
            ? 'Dispositivo collegato! Confronta il codice SAS e conferma.'
            : 'Device connected! Compare the SAS code and confirm.';
        notifyListeners();
      }
    } on ClientUpgradeRequiredException catch (ex) {
      compatibilityPolicy = CompatibilityPolicy(
        minClientVersionCode: ex.minClientVersionCode,
        minProtocolVersion: ex.minProtocolVersion,
      );
      phase = AppBootPhase.upgradeRequired;
      notifyListeners();
    } on ApiRequestException catch (ex) {
      if (ex.isDeviceUnknownOrRevoked && phase == AppBootPhase.paired) {
        isDeviceRevoked = true;
        isOffline = false;
        errorNotice = null;
        await _loadCachedEventsBestEffort();
        notifyListeners();
      }
    } catch (_) {
      // Transient network errors are ignored during silent background polling.
    } finally {
      _autoPollInFlight = false;
    }
  }

  Future<void> confirmSasAndDeliverRootKey() => _runGuarded(() async {
    final InviteStatusResponse? status = activeInviteStatus;
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    if (status == null ||
        !status.accepted ||
        status.acceptedDeviceId == null ||
        status.acceptedKemPublicKey == null) {
      throw _CalmUserException(s.inviteNotAcceptedYetError);
    }
    _lastKnownPeerLabel = status.acceptedLabel;
    await _repository.confirmSasAndDeliverRootKey(
      targetDeviceId: status.acceptedDeviceId!,
      targetKemPublicKey: status.acceptedKemPublicKey!,
    );
    identity = identity?.copyWith(pairingCompleted: true);
    _suppressedAutoPollToken = null;
    activeInvite = null;
    activeInviteStatus = null;
    activeSasCode = null;
    phase = AppBootPhase.paired;
    await _refreshPairedState();
    statusNotice = s.keysDeliveredNotice;
  });

  Future<void> acceptInvite({
    required String serverUrl,
    required String inviteToken,
    required String deviceLabel,
  }) => _runGuarded(() async {
    final parsed = InviteLinkCodec.parseInviteInputChecked(inviteToken);
    if (parsed.rejectedServerError != null) {
      throw _CalmUserException(
        DeepSkyStrings(languageCode).customServerInsecureError,
      );
    }
    final String? sasSecret = parsed.sasSecret;
    if (sasSecret == null || sasSecret.isEmpty) {
      throw _CalmUserException(
        DeepSkyStrings(languageCode).inviteMissingSasSecretError,
      );
    }
    try {
      DeepSkyCrypto.decodeSasSecretB64(sasSecret);
    } catch (_) {
      throw _CalmUserException(
        DeepSkyStrings(languageCode).inviteMissingSasSecretError,
      );
    }
    final String rawServer = (parsed.serverUrl ?? serverUrl).trim();
    final String resolvedServer;
    try {
      resolvedServer = InviteLinkCodec.normalizeServerUrl(rawServer);
    } on FormatException catch (ex) {
      throw _CalmUserException(
        ex.message.contains('HTTPS')
            ? DeepSkyStrings(languageCode).customServerInsecureError
            : DeepSkyStrings(languageCode).invalidServerAddress,
      );
    }
    activeServerUrl = resolvedServer;
    final String cleanLabel = deviceLabel.trim().isEmpty
        ? DeepSkyStrings(languageCode).defaultDeviceLabel
        : deviceLabel.trim();
    this.deviceLabel = cleanLabel;
    onboardingTabIndex = 1;
    pendingJoin = await _repository.acceptInvite(
      serverUrl: resolvedServer,
      inviteToken: parsed.inviteToken,
      sasSecret: sasSecret,
      deviceLabel: cleanLabel,
    );
    _lastKnownPeerLabel = pendingJoin!.peerLabel;
    identity = pendingJoin!.identity;
  });

  Future<void> completeJoinDelivery() => _runGuarded(() async {
    final PendingJoinSession? session = pendingJoin;
    if (session == null) {
      return;
    }
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    try {
      identity = await _repository.completeKeyDelivery(session: session);
    } on ApiRequestException catch (ex) {
      if (ex.statusCode == 404) {
        throw _CalmUserException(s.partnerNotConfirmedSasYetError);
      }
      if (ex.isClockSkew) {
        throw _CalmUserException(s.clockSkewError);
      }
      // AU-16: Do not wipe joining identity on an ambiguous 401 (could be a
      // proxy path rewrite or temporary auth mismatch); let the user retry or cancel.
      if (ex.statusCode == 401) {
        throw _CalmUserException(s.joinAuthCheckError);
      }
      rethrow;
    }
    _lastKnownPeerLabel = session.peerLabel;
    pendingJoin = null;
    phase = AppBootPhase.paired;
    await _refreshPairedState();
  });

  Future<void> cancelPendingJoin() => _runGuarded(() async {
    await _repository.clearIdentity();
    await _repository.clearPendingInvite();
    identity = null;
    pendingJoin = null;
    _lastKnownPeerLabel = null;
    _suppressedAutoPollToken = null;
    activeInvite = null;
    activeInviteStatus = null;
    activeSasCode = null;
    phase = AppBootPhase.unpaired;
    autoInviteAttempted = false;
    onboardingTabIndex = 1;
  });

  void returnToInviteScreen() {
    _suppressedAutoPollToken = activeInvite?.inviteToken;
    activeSasCode = null;
    activeInviteStatus = null;
    statusNotice = null;
    errorNotice = null;
    notifyListeners();
  }

  void setOnboardingTabIndex(int index) {
    onboardingTabIndex = index.clamp(0, 2);
  }

  /// Aborts an active SAS verification when the codes do not match (`S1-D07`).
  Future<void> cancelVerificationOnMismatch() => _runGuarded(() async {
    final String notice = DeepSkyStrings(languageCode)
        .verificationMismatchCancelledNotice;
    if (pendingJoin != null) {
      await _repository.clearIdentity();
      await _repository.clearPendingInvite();
      identity = null;
      pendingJoin = null;
      _lastKnownPeerLabel = null;
      activeInvite = null;
      activeInviteStatus = null;
      activeSasCode = null;
      phase = AppBootPhase.unpaired;
      autoInviteAttempted = false;
      onboardingTabIndex = 1;
      statusNotice = notice;
      return;
    }

    if (identity != null && !identity!.pairingCompleted) {
      await _repository.clearIdentity();
      await _repository.clearPendingInvite();
      identity = null;
      _lastKnownPeerLabel = null;
      activeInvite = null;
      activeInviteStatus = null;
      activeSasCode = null;
      phase = AppBootPhase.unpaired;
      autoInviteAttempted = true;
      onboardingTabIndex = 0;
      final String cleanLabel = deviceLabel.trim().isEmpty
          ? DeepSkyStrings(languageCode).defaultDeviceLabel
          : deviceLabel.trim();
      final result = await _repository.createInitialInvite(
        serverUrl: activeServerUrl,
        deviceLabel: cleanLabel,
      );
      identity = result.identity;
      _suppressedAutoPollToken = null;
      activeInvite = result.invite;
      phase = AppBootPhase.waiting;
      statusNotice = notice;
      return;
    }

    _suppressedAutoPollToken = null;
    activeInvite = null;
    activeInviteStatus = null;
    activeSasCode = null;
    statusNotice = notice;
  });

  Future<void> completeNameSetup(String rawName, {String? memberSlot}) =>
      _runGuarded(() async {
        final String trimmed = rawName.trim();
        final String resolved = trimmed.isEmpty
            ? DeepSkyStrings(languageCode).defaultDeviceLabel
            : trimmed;
        final LocalDeviceIdentity updated = await _repository
            .updateOwnDeviceLabel(
              deviceLabel: resolved,
              memberSlot: memberSlot,
              markNameSetupCompleted: true,
              bestEffortRemote: true,
            );
        identity = updated;
        deviceLabel = updated.deviceLabel;
        if (!isOffline && !isDeviceRevoked) {
          try {
            devices = await _repository.listDevices();
          } catch (_) {
            // Keep current cached devices if offline or server unreachable.
          }
        }
        _recomputeSceneState();
      });

  Future<void> skipNameSetup({String? memberSlot}) =>
      completeNameSetup(deviceLabel, memberSlot: memberSlot);

  /// Assigns this device's `'A'` / `'B'` member slot on demand (`IR-02`, `S3-APP-01`).
  Future<void> assignOwnMemberSlot(String memberSlot) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null) {
      return;
    }
    final LocalDeviceIdentity updated = await _repository.updateOwnDeviceLabel(
      deviceLabel: current.deviceLabel,
      memberSlot: memberSlot,
      bestEffortRemote: false,
    );
    identity = updated;
    if (!isOffline && !isDeviceRevoked) {
      try {
        devices = await _repository.listDevices();
      } catch (_) {}
    }
    _recomputeSceneState();
    statusNotice = DeepSkyStrings(languageCode)
        .memberSlotChangedNotice(slotDisplayLabel(memberSlot));
  });

  Future<void> updateDeviceLabelFromSettings(String rawName) =>
      _runGuarded(() async {
        final String trimmed = rawName.trim();
        if (trimmed.isEmpty) {
          return;
        }
        final LocalDeviceIdentity updated = await _repository
            .updateOwnDeviceLabel(
              deviceLabel: trimmed,
              markNameSetupCompleted: true,
              bestEffortRemote: false,
            );
        identity = updated;
        deviceLabel = updated.deviceLabel;
        if (!isOffline && !isDeviceRevoked) {
          try {
            devices = await _repository.listDevices();
          } catch (_) {}
        }
        statusNotice = DeepSkyStrings(languageCode).deviceNameUpdatedNotice;
      });

  Future<void> recoverWithKey({
    required String serverUrl,
    required String recoveryInput,
    required String deviceLabel,
  }) => _runGuarded(() async {
    final String cleanLabel = deviceLabel.trim().isEmpty
        ? DeepSkyStrings(languageCode).defaultDeviceLabel
        : deviceLabel.trim();
    try {
      identity = await _repository.recoverWithRecoveryKey(
        serverUrl: serverUrl.trim(),
        recoveryInput: recoveryInput.trim(),
        deviceLabel: cleanLabel,
      );
    } on ClientUpgradeRequiredException {
      rethrow;
    } on FormatException {
      throw _CalmUserException(
        DeepSkyStrings(languageCode).recoverCalmFailureMessage,
      );
    } on ApiRequestException {
      throw _CalmUserException(
        DeepSkyStrings(languageCode).recoverCalmFailureMessage,
      );
    }
    this.deviceLabel = cleanLabel;
    phase = AppBootPhase.paired;
    await _refreshPairedState();
    await _syncPendingRotatedPushToken();
  });

  Future<void> confirmRecoveryKeySaved() => _runGuarded(() async {
    identity = await _repository.confirmRecoveryKeySaved();
    statusNotice = languageCode == 'it'
        ? 'Chiave di recupero confermata.'
        : 'Recovery key confirmed.';
  });

  Future<void> _defaultHeartbeatHaptic() async {
    try {
      unawaited(HapticFeedback.lightImpact().catchError((_) {}));
      final Duration pause =
          heartbeatPause ??
          (Platform.environment.containsKey('FLUTTER_TEST')
              ? Duration.zero
              : const Duration(milliseconds: 120));
      if (pause > Duration.zero) {
        await Future<void>.delayed(pause);
      }
      unawaited(HapticFeedback.selectionClick().catchError((_) {}));
    } catch (_) {
      // Headless / non-haptic platforms ignore tactile feedback.
    }
  }

  Future<void> sendThinkingOfYou({String? note}) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || !current.recoverySavedConfirmed) {
      throw StateError('Conferma prima di aver salvato la chiave di recupero.');
    }
    if (isOffline) {
      throw StateError('Modalità offline attiva: sola lettura.');
    }
    if (isDeviceRevoked) {
      throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
    }
    final String cleanNote = note?.trim() ?? '';
    await _repository.sendEncryptedEvent(
      eventType: 'thinking_of_you',
      body: <String, Object?>{if (cleanNote.isNotEmpty) 'note': cleanNote},
      wakeupHint: 'wakeup.thinking_of_you',
    );
    await _refreshPairedState();
    lastSentThoughtNote = cleanNote.isEmpty ? null : cleanNote;
    thoughtSentEventSequence++;
    if (thoughtSentBannerDuration > Duration.zero) {
      showThoughtSentBanner = true;
      thoughtSentBannerSequence++;
    } else {
      showThoughtSentBanner = false;
    }
    if (_onHeartbeatHaptic != null) {
      await _onHeartbeatHaptic();
    } else {
      unawaited(_defaultHeartbeatHaptic());
    }
  });

  /// Shares or updates today's mood (`F-04`, `S4-APP-01`, `ADR-0013`) as an encrypted
  /// `mood_of_the_day` envelope with `wakeupHint: 'wakeup.new_moment'`.
  Future<void> setMoodOfTheDay({
    MoodPreset? preset,
    String? customEmoji,
    String? customLabel,
  }) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || !current.recoverySavedConfirmed) {
      throw StateError('Conferma prima di aver salvato la chiave di recupero.');
    }
    if (isOffline) {
      throw StateError('Modalità offline attiva: sola lettura.');
    }
    if (isDeviceRevoked) {
      throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
    }
    final Map<String, Object?> body;
    if (preset != null) {
      body = <String, Object?>{
        'presetKey': preset.wireKey,
        'emoji': preset.emoji,
      };
    } else {
      final String cleanLabel = MoodPreset.clampCustomLabel(customLabel ?? '');
      if (cleanLabel.isEmpty) {
        throw _CalmUserException(
          DeepSkyStrings(languageCode).moodCustomEmptyError,
        );
      }
      final String cleanEmoji = MoodPreset.normalizeCustomEmoji(customEmoji);
      body = <String, Object?>{
        'presetKey': MoodPreset.customWireKey,
        'emoji': cleanEmoji,
        'customLabel': cleanLabel,
      };
    }
    await _repository.sendEncryptedEvent(
      eventType: 'mood_of_the_day',
      body: body,
      wakeupHint: 'wakeup.new_moment',
      createdAtClient: _clockUtc(),
    );
    await _refreshPairedState();
    try {
      unawaited(HapticFeedback.selectionClick().catchError((_) {}));
    } catch (_) {
      // Headless / non-haptic platforms ignore tactile feedback.
    }
  });

  /// Clears all cached blob files even if [_blobService] was never initialized in this session (`R35-05`).
  Future<void> _clearBlobCacheDirectory() async {
    await _blobService?.clearLocalCache();
    try {
      final String? dirPath = await _nativeBridge.getBlobCacheRootDir();
      if (dirPath == null || dirPath.isEmpty) {
        return;
      }
      final Directory dir = Directory(dirPath);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Best-effort cache wipe.
    }
  }

  EncryptedBlobService _getBlobService(String serverUrl) {
    if (_blobService != null && _blobServiceServerUrl == serverUrl) {
      return _blobService!;
    }
    final BlobApiClient blobClient = BlobApiClient(
      baseUrl: serverUrl,
      httpClient: _httpClient,
      crypto: _crypto,
      clientVersionCode: _clientVersionCodeOverride ?? capabilities.versionCode,
      protocolVersion: protocolVersion,
    );
    _blobService = EncryptedBlobService(
      apiClient: blobClient,
      crypto: _crypto,
      cacheDirResolver: () async {
        final String? dirPath = await _nativeBridge.getBlobCacheRootDir();
        if (dirPath == null || dirPath.isEmpty) {
          return null;
        }
        return Directory(dirPath);
      },
    );
    _blobServiceServerUrl = serverUrl;
    return _blobService!;
  }

  /// Launches the native Android Photo Picker / desktop file picker and returns
  /// EXIF-stripped 16:9 JPEG bytes, or `null` if cancelled (`S5-AND-01`, `R35-06`, `S-05`).
  Future<Uint8List?> pickCountdownCoverPhoto() async {
    final Uint8List? raw = await _nativeBridge.pickCountdownCoverPhoto();
    if (raw == null || raw.isEmpty) {
      return null;
    }
    if (!kIsWeb && Platform.isWindows) {
      return Isolate.run(
        () => CoverPhotoProcessor.processToExifStripped16x9Jpeg(raw),
      );
    }
    return raw;
  }

  /// Returns cached cover bytes synchronously if already decrypted.
  Uint8List? peekCountdownCoverBytes(EncryptedBlobRef? ref) {
    if (ref == null) {
      return null;
    }
    return _countdownCoverBytesCache[ref.blobId];
  }

  /// Downloads (if needed) and decrypts a countdown cover photo (`S5-APP-01`, `ADR-0014`).
  Future<Uint8List?> loadCountdownCoverBytes(EncryptedBlobRef ref) async {
    final Uint8List? cached = _countdownCoverBytesCache[ref.blobId];
    if (cached != null) {
      return cached;
    }
    final LocalDeviceIdentity? current = identity;
    if (current == null) {
      return null;
    }
    try {
      final Uint8List bytes = await _getBlobService(current.serverUrl)
          .loadDecryptedBlob(identity: current, ref: ref);
      _countdownCoverBytesCache[ref.blobId] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Creates or updates a shared Countdown (`F-06`, `S5-APP-01`, `ADR-0014`).
  ///
  /// When [notifyPartner] is `true` (create or metadata edit), sends `wakeupHint: 'wakeup.new_moment'`.
  /// When `false` (todo-only toggle), sends `wakeupHint: 'none'` (`P-02`).
  Future<void> upsertCountdown({
    String? existingCountdownId,
    required String title,
    required String emoji,
    String? location,
    required DateTime targetAtUtc,
    EncryptedBlobRef? existingCoverBlob,
    Uint8List? newCoverPhotoBytes,
    bool removeCoverPhoto = false,
    List<CountdownTodoItem> todos = const <CountdownTodoItem>[],
    List<String> deletedTodoIds = const <String>[],
    bool notifyPartner = true,
  }) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || !current.recoverySavedConfirmed) {
      throw StateError('Conferma prima di aver salvato la chiave di recupero.');
    }
    if (isOffline) {
      throw StateError('Modalità offline attiva: sola lettura.');
    }
    if (isDeviceRevoked) {
      throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
    }

    final String cleanTitle = SharedCountdown.clampTitle(title);
    if (cleanTitle.isEmpty) {
      throw _CalmUserException(
        DeepSkyStrings(languageCode).countdownTitleRequiredError,
      );
    }
    final String cleanEmoji =
        MoodEmojiUtils.extractSingleEmoji(emoji.trim()) ??
        SharedCountdown.defaultEmoji;
    final String? cleanLocation = SharedCountdown.clampLocation(location);

    final bool isEditingExisting =
        existingCountdownId != null && existingCountdownId.trim().isNotEmpty;
    final String countdownId = isEditingExisting
        ? existingCountdownId.trim()
        : _crypto.generateUuidV4();

    EncryptedBlobRef? effectiveExistingCover = existingCoverBlob;
    if (isEditingExisting) {
      await _refreshPairedState();
      SharedCountdown? latestCountdown;
      for (final SharedCountdown item in sceneState.countdowns) {
        if (item.countdownId == countdownId) {
          latestCountdown = item;
          break;
        }
      }
      if (latestCountdown == null) {
        throw _CalmUserException(
          DeepSkyStrings(languageCode).countdownDeletedByPartnerError,
        );
      }
      if (!removeCoverPhoto &&
          (newCoverPhotoBytes == null || newCoverPhotoBytes.isEmpty) &&
          latestCountdown.coverBlob?.blobId != existingCoverBlob?.blobId) {
        effectiveExistingCover = latestCountdown.coverBlob;
      }
    }

    EncryptedBlobRef? resolvedBlob = removeCoverPhoto
        ? null
        : effectiveExistingCover;
    String? blobIdToDeleteAfterUpsert;
    EncryptedBlobRef? uploadedBlob;

    if (newCoverPhotoBytes != null && newCoverPhotoBytes.isNotEmpty) {
      uploadedBlob = await _getBlobService(current.serverUrl)
          .uploadEncryptedBlob(
            identity: current,
            plaintext: newCoverPhotoBytes,
            mimeType: 'image/jpeg',
          );
      _countdownCoverBytesCache[uploadedBlob.blobId] = newCoverPhotoBytes;
      if (effectiveExistingCover != null &&
          effectiveExistingCover.blobId != uploadedBlob.blobId) {
        blobIdToDeleteAfterUpsert = effectiveExistingCover.blobId;
      }
      resolvedBlob = uploadedBlob;
    } else if (removeCoverPhoto && effectiveExistingCover != null) {
      blobIdToDeleteAfterUpsert = effectiveExistingCover.blobId;
    }

    final DateTime nowUtc = _clockUtc();
    final List<CountdownTodoItem> sanitizedTodos = todos
        .map(
          (CountdownTodoItem t) => t.copyWith(
            id: t.id.trim().isEmpty ? _crypto.generateUuidV4() : t.id.trim(),
            text: CountdownTodoItem.clampText(t.text),
          ),
        )
        .where((CountdownTodoItem t) => t.text.isNotEmpty)
        .toList(growable: false);

    final SharedCountdown draft = SharedCountdown(
      countdownId: countdownId,
      title: cleanTitle,
      emoji: cleanEmoji,
      location: cleanLocation,
      targetAtUtc: targetAtUtc.toUtc(),
      coverBlob: resolvedBlob,
      todos: sanitizedTodos,
      deletedTodoIds: deletedTodoIds,
      updatedAtUtc: nowUtc,
      authorDeviceId: current.deviceId,
      authorMemberSlot: current.memberSlot,
    );

    try {
      await _repository.sendEncryptedEvent(
        eventType: 'countdown_upsert',
        body: draft.toEventBodyJson(),
        wakeupHint: notifyPartner ? 'wakeup.new_moment' : 'none',
        createdAtClient: nowUtc,
      );
    } catch (_) {
      if (uploadedBlob != null) {
        try {
          await _getBlobService(current.serverUrl)
              .deleteBlob(identity: current, blobId: uploadedBlob.blobId);
          _countdownCoverBytesCache.remove(uploadedBlob.blobId);
          _countdownCoverThumbCache.remove(uploadedBlob.blobId);
        } catch (_) {
          // Best-effort cleanup of orphaned blob if event send fails (R35-12).
        }
      }
      rethrow;
    }

    if (blobIdToDeleteAfterUpsert != null) {
      try {
        await _getBlobService(current.serverUrl)
            .deleteBlob(identity: current, blobId: blobIdToDeleteAfterUpsert);
        _countdownCoverBytesCache.remove(blobIdToDeleteAfterUpsert);
        _countdownCoverThumbCache.remove(blobIdToDeleteAfterUpsert);
      } catch (_) {
        // Best-effort cleanup of replaced cover photo.
      }
    }

    await _refreshPairedState();
    try {
      unawaited(HapticFeedback.selectionClick().catchError((_) {}));
    } catch (_) {}
  });

  /// Toggles a single todo item inside [countdown] without sending a noisy push (`P-02`).
  Future<void> toggleCountdownTodo({
    required SharedCountdown countdown,
    required String todoId,
  }) async {
    final DateTime nowUtc = _clockUtc();
    final List<CountdownTodoItem> updatedTodos = countdown.todos
        .map(
          (CountdownTodoItem item) => item.id == todoId
              ? item.copyWith(done: !item.done, updatedAtUtc: nowUtc)
              : item,
        )
        .toList(growable: false);
    await upsertCountdown(
      existingCountdownId: countdown.countdownId,
      title: countdown.title,
      emoji: countdown.emoji,
      location: countdown.location,
      targetAtUtc: countdown.targetAtUtc,
      existingCoverBlob: countdown.coverBlob,
      todos: updatedTodos,
      notifyPartner: false,
    );
  }

  /// Deletes [countdown] via a `countdown_delete` event (`wakeupHint: 'none'`)
  /// and cleans up any associated E2EE cover blob (`S5-APP-01`, `ADR-0014`).
  Future<void> deleteCountdown(
    SharedCountdown countdown,
  ) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || !current.recoverySavedConfirmed) {
      throw StateError('Conferma prima di aver salvato la chiave di recupero.');
    }
    if (isOffline) {
      throw StateError('Modalità offline attiva: sola lettura.');
    }
    if (isDeviceRevoked) {
      throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
    }
    final DateTime nowUtc = _clockUtc();
    await _repository.sendEncryptedEvent(
      eventType: 'countdown_delete',
      body: <String, Object?>{
        'countdownId': countdown.countdownId,
        'deletedAtUtc': nowUtc.toIso8601String(),
      },
      wakeupHint: 'none',
      createdAtClient: nowUtc,
    );
    if (countdown.coverBlob != null) {
      try {
        await _getBlobService(current.serverUrl)
            .deleteBlob(identity: current, blobId: countdown.coverBlob!.blobId);
        _countdownCoverBytesCache.remove(countdown.coverBlob!.blobId);
        _countdownCoverThumbCache.remove(countdown.coverBlob!.blobId);
      } catch (_) {
        // Best-effort blob deletion.
      }
    }
    await _refreshPairedState();
  });

  // ---------------------------------------------------------------------------
  // S3-6 Turn-based Drawing (`F-05`, `F-15`, `S-01`, `S-05`, `ADR-0016`)
  // ---------------------------------------------------------------------------

  /// Launches the native Android Photo Picker / desktop file picker and returns
  /// EXIF-stripped PNG bytes (`<= 512×512`) for stamping onto a drawing turn.
  Future<Uint8List?> pickDrawingPhotoSticker() async {
    final Uint8List? raw = await _nativeBridge.pickDrawingPhotoSticker();
    if (raw == null || raw.isEmpty) {
      return null;
    }
    if (!kIsWeb && Platform.isWindows) {
      return Isolate.run(
        () => DrawingLayerCompositor.processPhotoStickerToExifStrippedPng(raw),
      );
    }
    return raw;
  }

  /// Synchronously peeks cached plaintext PNG bytes for a drawing turn blob.
  Uint8List? peekDrawingTurnBytes(EncryptedBlobRef? ref) {
    if (ref == null) {
      return null;
    }
    return _drawingTurnBytesCache[ref.blobId];
  }

  /// Downloads (if needed) and decrypts a drawing turn's transparent PNG layer.
  Future<Uint8List?> loadDrawingTurnBytes(EncryptedBlobRef ref) async {
    final Uint8List? cached = _drawingTurnBytesCache[ref.blobId];
    if (cached != null) {
      return cached;
    }
    final LocalDeviceIdentity? current = identity;
    if (current == null) {
      return null;
    }
    try {
      final Uint8List bytes = await _getBlobService(current.serverUrl)
          .loadDecryptedBlob(identity: current, ref: ref);
      _drawingTurnBytesCache[ref.blobId] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Uploads a single transparent `1024×1024` RGBA PNG turn layer as an E2EE blob
  /// and appends a `drawing_turn_add` event with `wakeupHint: 'wakeup.new_moment'`.
  Future<String> submitDrawingTurn({
    String? existingDrawingId,
    required Uint8List layerPngBytes,
    required int nextTurnIndex,
    String? title,
    String? note,
  }) async {
    late String createdDrawingId;
    await _runGuarded(() async {
      final LocalDeviceIdentity? current = identity;
      if (current == null || !current.recoverySavedConfirmed) {
        throw StateError(
          'Conferma prima di aver salvato la chiave di recupero.',
        );
      }
      if (isOffline) {
        throw StateError('Modalità offline attiva: sola lettura.');
      }
      if (isDeviceRevoked) {
        throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
      }
      if (layerPngBytes.isEmpty) {
        throw _CalmUserException(
          DeepSkyStrings(languageCode).drawingEmptyCanvasError,
        );
      }

      final String drawingId =
          (existingDrawingId != null && existingDrawingId.trim().isNotEmpty)
          ? existingDrawingId.trim()
          : _crypto.generateUuidV4();
      createdDrawingId = drawingId;
      final String turnId = _crypto.generateUuidV4();
      final String? cleanTitle = SharedDrawing.clampTitle(title);
      final String? cleanNote = DrawingTurn.clampNote(note);

      final EncryptedBlobRef layerBlob =
          await _getBlobService(current.serverUrl).uploadEncryptedBlob(
            identity: current,
            plaintext: layerPngBytes,
            mimeType: 'image/png',
          );
      _drawingTurnBytesCache[layerBlob.blobId] = layerPngBytes;
      _drawingPreviewPngCache.removeWhere(
        (String key, _) => key.startsWith(drawingId),
      );

      final DateTime nowUtc = _clockUtc();
      try {
        await _repository.sendEncryptedEvent(
          eventType: 'drawing_turn_add',
          body: <String, Object?>{
            'drawingId': drawingId,
            'turnId': turnId,
            'turnIndex': nextTurnIndex < 1 ? 1 : nextTurnIndex,
            if (cleanTitle != null && cleanTitle.isNotEmpty)
              'title': cleanTitle,
            if (cleanNote != null && cleanNote.isNotEmpty) 'note': cleanNote,
            'layerBlob': layerBlob.toJson(),
            'updatedAtUtc': nowUtc.toIso8601String(),
          },
          wakeupHint: 'wakeup.new_moment',
          createdAtClient: nowUtc,
        );
      } catch (_) {
        try {
          await _getBlobService(current.serverUrl)
              .deleteBlob(identity: current, blobId: layerBlob.blobId);
          _drawingTurnBytesCache.remove(layerBlob.blobId);
        } catch (_) {
          // Best-effort cleanup of orphaned turn blob.
        }
        rethrow;
      }

      await _refreshPairedState();
      try {
        unawaited(HapticFeedback.selectionClick().catchError((_) {}));
      } catch (_) {}
    });
    return createdDrawingId;
  }

  /// Archives or unarchives a collaborative drawing (`wakeupHint: 'none'`, `P-02`).
  Future<void> setDrawingArchived(
    SharedDrawing drawing, {
    required bool archived,
  }) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || !current.recoverySavedConfirmed) {
      throw StateError('Conferma prima di aver salvato la chiave di recupero.');
    }
    if (isOffline) {
      throw StateError('Modalità offline attiva: sola lettura.');
    }
    if (isDeviceRevoked) {
      throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
    }
    final DateTime nowUtc = _clockUtc();
    await _repository.sendEncryptedEvent(
      eventType: 'drawing_archive',
      body: <String, Object?>{
        'drawingId': drawing.drawingId,
        'archived': archived,
        'updatedAtUtc': nowUtc.toIso8601String(),
      },
      wakeupHint: 'none',
      createdAtClient: nowUtc,
    );
    await _refreshPairedState();
  });

  /// Deletes a drawing via `drawing_delete` (`wakeupHint: 'none'`) and performs
  /// best-effort deletion of all turn layer blobs to reclaim quota (`AD-07`).
  Future<void> deleteDrawing(SharedDrawing drawing) => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null || !current.recoverySavedConfirmed) {
      throw StateError('Conferma prima di aver salvato la chiave di recupero.');
    }
    if (isOffline) {
      throw StateError('Modalità offline attiva: sola lettura.');
    }
    if (isDeviceRevoked) {
      throw StateError(DeepSkyStrings(languageCode).revokedDeviceBanner);
    }
    final DateTime nowUtc = _clockUtc();
    await _repository.sendEncryptedEvent(
      eventType: 'drawing_delete',
      body: <String, Object?>{
        'drawingId': drawing.drawingId,
        'deletedAtUtc': nowUtc.toIso8601String(),
      },
      wakeupHint: 'none',
      createdAtClient: nowUtc,
    );
    for (final String blobId in drawing.allBlobIds) {
      try {
        await _getBlobService(current.serverUrl)
            .deleteBlob(identity: current, blobId: blobId);
        _drawingTurnBytesCache.remove(blobId);
      } catch (_) {
        // Best-effort blob cleanup.
      }
    }
    _drawingPreviewPngCache.removeWhere(
      (String key, _) => key.startsWith(drawing.drawingId),
    );
    await _refreshPairedState();
  });

  Future<void> refreshSync() => _runGuarded(() async {
    await _refreshPairedState();
  });

  Future<void> createEnrollmentInvite({String? targetMemberSlot}) =>
      _runGuarded(() async {
        _suppressedAutoPollToken = null;
        activeInvite = await _repository.createEnrollmentInvite(
          targetMemberSlot: targetMemberSlot,
        );
        activeInviteStatus = null;
        activeSasCode = null;
        statusNotice = DeepSkyStrings(languageCode).enrollmentInviteReadyNotice;
      });

  void cancelActiveInvite() {
    _suppressedAutoPollToken = null;
    activeInvite = null;
    activeInviteStatus = null;
    activeSasCode = null;
    statusNotice = null;
    errorNotice = null;
    notifyListeners();
  }

  Future<void> revokeDevice(String targetDeviceId) => _runGuarded(() async {
    identity = await _repository.revokeDevice(targetDeviceId);
    devices = await _repository.listDevices();
  });

  /// Unlinks ONLY this device from the couple (if active) and clears local storage.
  ///
  /// Works even if this device is already revoked (`401`) or offline.
  Future<void> unlinkCurrentDevice() => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    final bool skipRemote = isDeviceRevoked || isOffline;
    _isUnpairing = true;
    try {
      if (current != null && !skipRemote) {
        try {
          await PushApiClient(apiClient: _createApiClient(current.serverUrl))
              .unregisterToken(identity: current);
        } catch (_) {}
      }
      await _repository.unlinkCurrentDevice(localOnly: skipRemote);
      await _wipeLocalWidgetAndPushState();
      _resetToUnpairedState();
      await _clearWidgetDataBestEffort();
      statusNotice = DeepSkyStrings(languageCode).localResetDoneNotice;
    } catch (_) {
      _lastSyncedWidgetSignature = null;
      rethrow;
    } finally {
      _isUnpairing = false;
    }
  });

  /// Dissolves the entire couple unilaterally (`S-03`) and clears local storage.
  Future<void> unpairCouple() => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    _isUnpairing = true;
    try {
      // R5b-09: Only wipe widgets/wallpaper/base photo after server confirms unpair.
      await _repository.unpairCouple();
      if (current != null) {
        try {
          await PushApiClient(apiClient: _createApiClient(current.serverUrl))
              .unregisterToken(identity: current);
        } catch (_) {}
      }
      await _wipeLocalWidgetAndPushState();
      _resetToUnpairedState();
      await _clearWidgetDataBestEffort();
    } catch (_) {
      // Keep existing widgets/wallpaper intact on failure and allow next sync to retry.
      _lastSyncedWidgetSignature = null;
      rethrow;
    } finally {
      _isUnpairing = false;
    }
  });

  Future<void> _wipeLocalWidgetAndPushState() async {
    try {
      await _nativeBridge.clearRuntimePushConfig();
    } catch (_) {}
    try {
      await _nativeBridge.clearCountdownReminders();
    } catch (_) {}
    await _clearWidgetDataBestEffort();
    try {
      await _clearBlobCacheDirectory();
    } catch (_) {}
    // R5b-08: Reset device-local widget & lock-screen privacy opt-ins on unpair.
    localSceneViewState = localSceneViewState.copyWith(
      discreetHomeWidgets: false,
      showFullDetailsOnLockScreen: false,
      lockScreenWallpaperEnabled: false,
      lockScreenBackdropMode: LockScreenBackdropMode.sky,
      lockScreenVerticalOffsetPercent:
          LocalSceneViewState.defaultLockScreenOffsetPercent,
      lockScreenHorizontalOffsetPercent:
          LocalSceneViewState.defaultLockScreenHorizontalOffsetPercent,
      lockScreenCardShape: LockScreenCardShape.card,
      lockScreenScalePercent: LocalSceneViewState.defaultLockScreenScalePercent,
      lockCountdownEnabled: true,
      lockDrawingEnabled: false,
      lockDrawingShape: LockScreenCardShape.card,
      lockDrawingScalePercent:
          LocalSceneViewState.defaultLockScreenScalePercent,
      lockDrawingHorizontalOffsetPercent:
          LocalSceneViewState.defaultLockScreenHorizontalOffsetPercent,
      lockDrawingVerticalOffsetPercent:
          LocalSceneViewState.defaultLockDrawingVerticalOffsetPercent,
    );
    try {
      await _localSceneStore.save(localSceneViewState);
    } catch (_) {}
  }

  Future<void> _clearWidgetDataBestEffort() async {
    try {
      await _nativeBridge.clearWidgetData();
    } catch (_) {}
  }

  void _resetToUnpairedState() {
    identity = null;
    events = const <CachedEventEntry>[];
    devices = const <DeviceSummary>[];
    _countdownCoverBytesCache.clear();
    _countdownCoverThumbCache.clear();
    _drawingTurnBytesCache.clear();
    _drawingPreviewPngCache.clear();
    _lastSyncedRemindersSignature = null;
    _lastSyncedWidgetSignature = null;
    _inFlightWidgetCoverBlobId = null;
    widgetCapabilities = const WidgetCapabilities();
    lockScreenBasePhotoPreview = null;
    widgetBusy = false;
    widgetFeedback = null;
    widgetFeedbackIsError = false;
    _firedDesktopReminderIds.clear();
    _lastDesktopNotifiedPartnerSeq = null;
    _suppressedAutoPollToken = null;
    activeInvite = null;
    activeInviteStatus = null;
    activeSasCode = null;
    pendingJoin = null;
    _lastKnownPeerLabel = null;
    pushStatus = null;
    pushFeedback = null;
    pushFeedbackIsError = false;
    showThoughtSentBanner = false;
    lastSentThoughtNote = null;
    isOffline = false;
    isDeviceRevoked = false;
    autoInviteAttempted = false;
    onboardingTabIndex = 0;
    activeServerUrl = defaultServerUrl;
    sceneState = const SceneStateSnapshot(
      slotStates: <String, String>{'window': 'calm'},
    );
    phase = AppBootPhase.unpaired;
  }

  Future<void> enableRuntimePush() => _runGuarded(() async {
    final LocalDeviceIdentity? current = identity;
    if (current == null) {
      return;
    }
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    pushFeedback = null;
    pushFeedbackIsError = false;
    try {
      final PushApiClient pushApi = PushApiClient(
        apiClient: _createApiClient(current.serverUrl),
      );
      final RuntimeFirebaseConfig config = await pushApi
          .fetchRuntimeConfig()
          .timeout(const Duration(seconds: 15));
      if (!config.enabled || !config.isComplete) {
        throw _CalmUserException(s.pushServerDisabledError);
      }
      final bool granted = await _nativeBridge.requestNotificationPermission();
      await _refreshNativePushStatusBestEffort();
      if (!granted) {
        throw _CalmUserException(s.pushPermissionDeniedError);
      }
      final String fcmToken = await _nativeBridge.configureRuntimePush(config);
      await pushApi
          .registerToken(identity: current, fcmToken: fcmToken)
          .timeout(const Duration(seconds: 15));
      await _refreshNativePushStatusBestEffort();
      pushPromptDismissed = true;
      await _keyStore.write(_pushPromptDismissedStorageKey, 'true');
      final String okMessage = languageCode == 'it'
          ? 'Notifiche discrete attivate su questo dispositivo.'
          : 'Quiet notifications enabled on this device.';
      pushFeedback = okMessage;
      pushFeedbackIsError = false;
      statusNotice = okMessage;
    } on _CalmUserException catch (ex) {
      pushFeedback = ex.message;
      pushFeedbackIsError = true;
      rethrow;
    } on PlatformException catch (ex) {
      await _refreshNativePushStatusBestEffort();
      final String msg = switch (ex.code) {
        'gms_unavailable' => s.pushGmsUnavailableError,
        'fcm_token_timeout' => s.pushTimeoutError,
        _ => s.pushTokenFailedError(
          (ex.message?.trim().isNotEmpty ?? false)
              ? ex.message!.trim()
              : ex.code,
        ),
      };
      pushFeedback = msg;
      pushFeedbackIsError = true;
      throw _CalmUserException(msg);
    } on TimeoutException {
      await _refreshNativePushStatusBestEffort();
      final String msg = s.pushTimeoutError;
      pushFeedback = msg;
      pushFeedbackIsError = true;
      throw _CalmUserException(msg);
    } catch (ex) {
      await _refreshNativePushStatusBestEffort();
      final String msg = s.pushTokenFailedError(ex.toString());
      pushFeedback = msg;
      pushFeedbackIsError = true;
      throw _CalmUserException(msg);
    }
  });

  Future<void> _refreshNativePushStatusBestEffort() async {
    if (!_canQueryNativeChannels) {
      return;
    }
    try {
      pushStatus = await _nativeBridge.getPushStatus();
    } catch (_) {
      // Ignore on unsupported hosts or transient channel errors.
    }
  }

  Future<void> refreshPushStatus() async {
    if (!_canQueryNativeChannels || phase != AppBootPhase.paired) {
      return;
    }
    await _refreshNativePushStatusBestEffort();
    notifyListeners();
  }

  Future<bool> openNotificationSettings() =>
      _nativeBridge.openNotificationSettings();

  Future<void> dismissPushPrompt() async {
    pushPromptDismissed = true;
    await _keyStore.write(_pushPromptDismissedStorageKey, 'true');
    notifyListeners();
  }

  Future<void> setUpdateChannel(UpdateChannel channel) async {
    if (updateChannel == channel) {
      return;
    }
    updateChannel = channel;
    _bgApkUpdateCheckFuture = null;
    availableUpdate = null;
    updateFeedback = null;
    await _keyStore.write(_updateChannelStorageKey, channel.storageValue);
    notifyListeners();
  }

  Future<bool> shareText({required String text, String? subject}) =>
      _nativeBridge.shareText(text: text, subject: subject);

  /// Reference-counted `FLAG_SECURE` toggle (`CA-10`, `AU-24`).
  Future<void> setSecureScreen(bool enabled) =>
      enabled ? acquireSecureScreen() : releaseSecureScreen();

  Future<void> copySensitiveText(String text, {int clearAfterSeconds = 45}) =>
      _nativeBridge.copySensitiveText(
        text,
        clearAfterSeconds: clearAfterSeconds,
      );

  void setAllowCustomUpdateTrustAnchor(bool enabled) {
    if (allowCustomUpdateTrustAnchor == enabled) {
      return;
    }
    allowCustomUpdateTrustAnchor = enabled;
    availableUpdate = null;
    updateFeedback = null;
    notifyListeners();
  }

  bool get shouldShowHomeUpdateBanner {
    final ApkReleaseManifest? update = availableUpdate;
    if (update == null ||
        phase != AppBootPhase.paired ||
        needsSpaceSetup ||
        needsRecoveryKeySetup ||
        isOffline ||
        isDeviceRevoked) {
      return false;
    }
    if (update.versionCode <= capabilities.versionCode) {
      return false;
    }
    final int? dismissed = localSceneViewState.dismissedUpdateVersionCode;
    return dismissed == null || update.versionCode > dismissed;
  }

  Future<void> dismissHomeUpdateBanner() async {
    final ApkReleaseManifest? update = availableUpdate;
    if (update == null) {
      return;
    }
    localSceneViewState = localSceneViewState.copyWith(
      dismissedUpdateVersionCode: update.versionCode,
    );
    await _localSceneStore.save(localSceneViewState);
    notifyListeners();
  }

  Future<void>? _bgApkUpdateCheckFuture;

  /// Silently checks the active channel (`stable` / `preview`) for a signed APK update
  /// on paired startup and resume (`F-19`, `N-10`, `PD-18`). Never auto-downloads APKs.
  Future<void> checkForUpdatesInBackground() {
    if (_bgApkUpdateCheckFuture != null) {
      return _bgApkUpdateCheckFuture!;
    }
    final Future<void> run = _runBackgroundApkUpdateCheck();
    _bgApkUpdateCheckFuture = run.whenComplete(() {
      if (identical(_bgApkUpdateCheckFuture, run)) {
        _bgApkUpdateCheckFuture = null;
      }
    });
    return _bgApkUpdateCheckFuture!;
  }

  Future<void> _runBackgroundApkUpdateCheck() async {
    final UpdateChannel checkedChannel = updateChannel;
    if (phase != AppBootPhase.paired ||
        isOffline ||
        isDeviceRevoked ||
        busy ||
        trustedUpdatePublicKeyB64.trim().isEmpty) {
      return;
    }
    try {
      final Uri sourceBaseUri = await _updateService.resolveChannelBaseUri(
        sourceInput: defaultUpdateSource,
        channel: checkedChannel,
      );
      final ApkUpdateCheckResult res = await _updateService.checkForUpdate(
        sourceBaseUri: sourceBaseUri,
        trustedPublicKey: ApkUpdateService.parseEd25519PublicKey(
          trustedUpdatePublicKeyB64.trim(),
        ),
        currentApp: capabilities,
        force: false,
        nowUtc: _clockUtc,
      );
      final ApkReleaseManifest? manifest = res.manifest;
      if (updateChannel == checkedChannel &&
          manifest != null &&
          manifest.versionCode > capabilities.versionCode) {
        availableUpdate = manifest;
        notifyListeners();
      }
    } catch (_) {
      // Silent background update check never surfaces errors on Home.
    }
  }

  Future<void> checkForUpdates({
    required String source,
    required String trustedKeyB64,
    bool force = true,
  }) => _runGuarded(() async {
    updateFeedback = null;
    final String effectiveSource =
        (allowCustomUpdateTrustAnchor && source.trim().isNotEmpty)
        ? source.trim()
        : defaultUpdateSource;
    final String keyToUse =
        (allowCustomUpdateTrustAnchor && trustedKeyB64.trim().isNotEmpty)
        ? trustedKeyB64.trim()
        : trustedUpdatePublicKeyB64.trim();
    if (keyToUse.isEmpty) {
      final String message = languageCode == 'it'
          ? 'Inserisci la chiave pubblica Ed25519 delle release firmate.'
          : 'Enter the Ed25519 public key for signed releases.';
      updateFeedback = message;
      throw _CalmUserException(message);
    }
    final Uri sourceBaseUri;
    try {
      sourceBaseUri = await _updateService.resolveChannelBaseUri(
        sourceInput: effectiveSource,
        channel: updateChannel,
      );
    } on FormatException catch (ex) {
      updateFeedback = languageCode == 'it'
          ? 'Sorgente aggiornamenti non valida (${ex.message}).'
          : 'Invalid update source (${ex.message}).';
      rethrow;
    } on ApkUpdateException catch (ex) {
      updateFeedback = ex.localizedMessage(languageCode);
      rethrow;
    }
    final ApkUpdateCheckResult res;
    try {
      res = await _updateService.checkForUpdate(
        sourceBaseUri: sourceBaseUri,
        trustedPublicKey: ApkUpdateService.parseEd25519PublicKey(keyToUse),
        currentApp: capabilities,
        force: force,
      );
    } on FormatException catch (ex) {
      updateFeedback = languageCode == 'it'
          ? 'Chiave pubblica Ed25519 non valida (${ex.message}).'
          : 'Invalid Ed25519 public key (${ex.message}).';
      rethrow;
    }
    availableUpdate = res.manifest;
    final bool isIt = languageCode == 'it';
    switch (res.status) {
      case ApkUpdateCheckStatus.updateAvailable:
        updateFeedback = isIt
            ? 'Nuova versione disponibile (${updateChannel.localizedLabel(languageCode)}): ${res.manifest!.versionName} (${res.manifest!.versionCode}).'
            : 'Update available (${updateChannel.localizedLabel(languageCode)}): ${res.manifest!.versionName} (${res.manifest!.versionCode}).';
      case ApkUpdateCheckStatus.upToDate:
        updateFeedback = isIt
            ? 'Hai già l\'ultima versione disponibile.'
            : 'You already have the latest version.';
      case ApkUpdateCheckStatus.notModified304:
        updateFeedback = res.manifest != null
            ? (isIt
                  ? 'Aggiornamento già pronto: ${res.manifest!.versionName}.'
                  : 'Update already ready: ${res.manifest!.versionName}.')
            : (isIt
                  ? 'Nessun nuovo rilascio rispetto all\'ultimo controllo.'
                  : 'No new release since the last check.');
      case ApkUpdateCheckStatus.throttledByCooldown:
        updateFeedback = isIt
            ? 'Controllo recente già eseguito.'
            : 'Already checked recently.';
    }
  });

  Future<void> downloadAndInstallUpdate({required String source}) =>
      _runGuarded(() async {
        final ApkReleaseManifest? manifest = availableUpdate;
        if (manifest == null) {
          return;
        }
        final bool canInstall = await _nativeBridge.canRequestPackageInstalls();
        if (!canInstall) {
          await _nativeBridge.openInstallPermissionSettings();
          updateFeedback = languageCode == 'it'
              ? 'Abilita "Installa app sconosciute" per Deep Sky e riprova.'
              : 'Enable "Install unknown apps" for Deep Sky and try again.';
          return;
        }
        final UpdateStorageInfo storage = await _nativeBridge
            .getUpdateStorageInfo();
        updateDownloadProgress = 0.0;
        _recomputeSceneState();
        notifyListeners();
        try {
          final String effectiveSource =
              (allowCustomUpdateTrustAnchor && source.trim().isNotEmpty)
              ? source.trim()
              : defaultUpdateSource;
          final Uri sourceBaseUri = await _updateService.resolveChannelBaseUri(
            sourceInput: effectiveSource,
            channel: updateChannel,
          );
          final file = await _updateService.downloadAndVerifyApk(
            sourceBaseUri: sourceBaseUri,
            manifest: manifest,
            stagingDir: storage.stagingDir,
            availableBytes: storage.availableBytes,
            onProgress: (int received, int total) {
              if (total > 0) {
                updateDownloadProgress = (received / total).clamp(0.0, 1.0);
                notifyListeners();
              }
            },
          );
          final String result = await _updateService.installApkFile(file);
          updateFeedback = languageCode == 'it'
              ? 'Installazione avviata ($result).'
              : 'Installation started ($result).';
        } finally {
          updateDownloadProgress = null;
          _recomputeSceneState();
          notifyListeners();
        }
      });

  void toggleNightMode() {
    isNight = !isNight;
    if (localSceneViewState.skyPreference != SkyTimePreference.auto) {
      localSceneViewState = localSceneViewState.copyWith(
        skyPreference: isNight
            ? SkyTimePreference.night
            : SkyTimePreference.day,
      );
      unawaited(_localSceneStore.save(localSceneViewState));
    }
    _recomputeSceneState();
    notifyListeners();
  }

  void toggleReduceMotion() {
    reduceMotion = !reduceMotion;
    notifyListeners();
  }

  void togglePetOverride() {
    petOverrideActive = !petOverrideActive;
    assetOverrides = petOverrideActive
        ? assetOverrides.withOverride(
            slotId: 'pet',
            layerId: 'pet_body',
            overrideAsset: 'assets/pet_fox_override.png',
          )
        : assetOverrides.withoutOverride(slotId: 'pet', layerId: 'pet_body');
    notifyListeners();
  }

  Future<void> setLanguageCode(String code) async {
    languageCode = code == 'en' ? 'en' : 'it';
    localSceneViewState = localSceneViewState.copyWith(
      languageCode: languageCode,
    );
    await _localSceneStore.save(localSceneViewState);
    if (_canQueryNativeChannels) {
      unawaited(_nativeBridge.setNotificationLanguage(languageCode));
    }
    unawaited(_syncWidgetProjection(force: true));
    notifyListeners();
  }

  Future<void> setQuietHours({
    bool? enabled,
    int? startMinutes,
    int? endMinutes,
  }) async {
    final bool nextEnabled = enabled ?? localSceneViewState.quietHoursEnabled;
    final int nextStart =
        (startMinutes ?? localSceneViewState.quietHoursStartMinutes).clamp(
          0,
          1439,
        );
    final int nextEnd = (endMinutes ?? localSceneViewState.quietHoursEndMinutes)
        .clamp(0, 1439);
    localSceneViewState = localSceneViewState.copyWith(
      quietHoursEnabled: nextEnabled,
      quietHoursStartMinutes: nextStart,
      quietHoursEndMinutes: nextEnd,
    );
    await _localSceneStore.save(localSceneViewState);
    if (_canQueryNativeChannels) {
      unawaited(
        _nativeBridge.setQuietHours(
          enabled: nextEnabled,
          startMinutes: nextStart,
          endMinutes: nextEnd,
        ),
      );
    }
    notifyListeners();
  }

  void setDeviceLabel(String label) {
    final String trimmed = label.trim();
    if (trimmed.isEmpty) {
      return;
    }
    deviceLabel = trimmed;
    notifyListeners();
  }

  void setErrorNotice(String message) {
    errorNotice = message;
    notifyListeners();
  }

  void clearNotices() {
    statusNotice = null;
    errorNotice = null;
    notifyListeners();
  }

  Future<void> _runGuarded(Future<void> Function() action) async {
    busy = true;
    statusNotice = null;
    errorNotice = null;
    notifyListeners();
    try {
      await action();
    } on ClientUpgradeRequiredException catch (ex) {
      compatibilityPolicy = CompatibilityPolicy(
        minClientVersionCode: ex.minClientVersionCode,
        minProtocolVersion: ex.minProtocolVersion,
      );
      phase = AppBootPhase.upgradeRequired;
    } on ApkUpdateException catch (ex) {
      final String msg = ex.localizedMessage(languageCode);
      errorNotice = msg;
      updateFeedback = msg;
    } on _CalmUserException catch (ex) {
      errorNotice = ex.message;
    } on ApiRequestException catch (ex) {
      if (ex.isDeviceUnknownOrRevoked && phase == AppBootPhase.paired) {
        isDeviceRevoked = true;
        isOffline = false;
        errorNotice = null;
        await _loadCachedEventsBestEffort();
      } else {
        errorNotice = _friendlyErrorMessage(ex);
      }
    } catch (error) {
      errorNotice = _friendlyErrorMessage(error);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Maps raw exceptions to calm localized user-facing copy (`AU-16`, `AU-17`).
  String _friendlyErrorMessage(Object error) {
    final DeepSkyStrings s = DeepSkyStrings(languageCode);
    if (error is _CalmUserException) {
      return error.message;
    }
    if (error is ContentPackException) {
      return error.localizedMessage(languageCode);
    }
    if (error is ApkUpdateException) {
      return error.localizedMessage(languageCode);
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      return s.networkErrorGeneric;
    }
    if (error is ApiRequestException) {
      if (error.isClockSkew) {
        return s.clockSkewError;
      }
      if (error.statusCode == 429) {
        return s.rateLimitedError;
      }
      if (error.statusCode == 413) {
        return s.payloadTooLargeError;
      }
      if (error.statusCode == 507 ||
          error.errorCode == 'COUPLE_STORAGE_QUOTA_EXCEEDED') {
        return s.coupleStorageQuotaExceededError;
      }
      if (error.statusCode == 409) {
        return s.conflictErrorGeneric;
      }
      if (error.statusCode >= 500) {
        return s.serverErrorGeneric;
      }
      if (error.statusCode == 401) {
        return s.joinAuthCheckError;
      }
      return s.unexpectedErrorGeneric;
    }
    return s.unexpectedErrorGeneric;
  }

  Uint8List? get recoverySeed => identity?.recoverySeed;
}

class _CalmUserException implements Exception {
  const _CalmUserException(this.message);

  final String message;

  @override
  String toString() => message;
}
