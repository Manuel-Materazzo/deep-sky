import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:deep_sky/data/couple_api_client.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/drawing_dashboard_page.dart';
import 'package:deep_sky/presentation/screens/settings_page.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/presentation/widgets/countdown_editor_sheet.dart';
import 'package:deep_sky/presentation/widgets/countdown_home_card.dart';
import 'package:deep_sky/presentation/widgets/countdown_list_sheet.dart';
import 'package:deep_sky/presentation/widgets/invite_verification_section.dart';
import 'package:deep_sky/presentation/widgets/mood_composer_sheet.dart';
import 'package:deep_sky/presentation/widgets/thought_composer_sheet.dart';
import 'package:deep_sky/presentation/widgets/thought_history_sheet.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:deep_sky/scene/hybrid_scene_canvas.dart';
import 'package:deep_sky/scene/scene_manifest.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Authenticated couple space shell (`S3-2`, `F-02`, `F-03`, `DD-04`, `P-07`, `S-05`).
///
/// Header displays only the room title on the left and a single Settings action on the right
/// (zero online presence indicators). Bottom navigation exposes only `Casa` and `Noi` in `S3-2`.
class HomeShellPage extends StatefulWidget {
  const HomeShellPage({super.key, required this.controller});

  final DeepSkyController controller;

  @override
  State<HomeShellPage> createState() => _HomeShellPageState();
}

class _HomeShellPageState extends State<HomeShellPage> {
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocusNode = FocusNode();
  final TextEditingController _replyNoteController = TextEditingController();
  final FocusNode _replyNoteFocusNode = FocusNode();
  final ScrollController _panController = ScrollController();

  Timer? _skyRefreshTimer;
  Timer? _thoughtSentBannerTimer;
  int _handledThoughtSentSequence = 0;
  int _handledHomeNavSequence = 0;
  int _handledDrawingNavSequence = 0;
  int _navIndex = 0;
  bool _panCentered = false;
  String? _enrollmentTargetSlot;

  @override
  void initState() {
    super.initState();
    _handledHomeNavSequence = widget.controller.homeNavigationRequestSequence;
    _handledDrawingNavSequence =
        widget.controller.drawingNavigationRequestSequence;
    widget.controller.addListener(_syncControllerEvents);
    _syncControllerEvents();
    if (widget.controller.enableSkyRefreshTimer) {
      _skyRefreshTimer = Timer.periodic(
        const Duration(seconds: 60),
        (_) => widget.controller.refreshLocalSkyPeriod(),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      // IR-03: a file-system pack only counts as booted once its active layers decoded
      // (see `_onActiveLayersResolved`); bundled assets cannot be a bad downloaded pack.
      if (!widget.controller.activePackIsFileSystem) {
        widget.controller.markHomeBootSucceeded();
      }
      _centerPanoramicSceneIfNeeded();
    });
  }

  @override
  void didUpdateWidget(covariant HomeShellPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncControllerEvents);
      widget.controller.addListener(_syncControllerEvents);
      _handledThoughtSentSequence = 0;
      _handledHomeNavSequence = widget.controller.homeNavigationRequestSequence;
      _handledDrawingNavSequence =
          widget.controller.drawingNavigationRequestSequence;
      _syncControllerEvents();
    }
  }

  /// `IR-03`: reset `packBootAttempts` only when every active layer of a file-system pack
  /// resolved; a decode failure leaves the counter so the rollback guard can trigger.
  void _onActiveLayersResolved(bool allOk) {
    if (!mounted || !allOk) {
      return;
    }
    widget.controller.markHomeBootSucceeded();
  }

  void _syncControllerEvents() {
    final DeepSkyController c = widget.controller;
    if (c.homeNavigationRequestSequence != _handledHomeNavSequence) {
      _handledHomeNavSequence = c.homeNavigationRequestSequence;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
        if (_navIndex != 0) {
          setState(() => _navIndex = 0);
        }
      });
    }
    if (c.drawingNavigationRequestSequence != _handledDrawingNavSequence) {
      _handledDrawingNavSequence = c.drawingNavigationRequestSequence;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
        if (_navIndex != 1) {
          setState(() => _navIndex = 1);
        }
      });
    }
    if (!c.showThoughtSentBanner) {
      _thoughtSentBannerTimer?.cancel();
      _thoughtSentBannerTimer = null;
      return;
    }
    if (c.thoughtSentBannerSequence != _handledThoughtSentSequence) {
      _handledThoughtSentSequence = c.thoughtSentBannerSequence;
      _thoughtSentBannerTimer?.cancel();
      final Duration duration = c.thoughtSentBannerDuration;
      if (duration > Duration.zero) {
        _thoughtSentBannerTimer = Timer(duration, () {
          if (!mounted) {
            return;
          }
          widget.controller.dismissThoughtSentBanner();
        });
      }
    }
  }

  void _centerPanoramicSceneIfNeeded() {
    if (_panCentered || !_panController.hasClients) {
      return;
    }
    final double maxExtent = _panController.position.maxScrollExtent;
    if (maxExtent > 0) {
      _panController.jumpTo(maxExtent / 2);
      _panCentered = true;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncControllerEvents);
    _skyRefreshTimer?.cancel();
    _thoughtSentBannerTimer?.cancel();
    _noteController.dispose();
    _noteFocusNode.dispose();
    _replyNoteController.dispose();
    _replyNoteFocusNode.dispose();
    _panController.dispose();
    super.dispose();
  }

  Future<void> _openSettings(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(controller: widget.controller),
      ),
    );
  }

  Future<void> _openThoughtHistory(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
  ) {
    return showThoughtHistorySheet(
      context: context,
      events: c.events,
      myDeviceId: c.identity?.deviceId,
      myMemberSlot: c.identity?.memberSlot,
      deviceMemberSlots: c.deviceMemberSlots,
      myDisplayName: c.identity?.deviceLabel,
      partnerDisplayName: c.partnerDisplayLabel,
      nowLocal: c.nowLocal,
      strings: s,
    );
  }

  Widget _buildThoughtHistoryButton(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    return IconButton(
      key: const Key('open-thought-history-button'),
      tooltip: s.thoughtHistoryButtonTooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed: () => _openThoughtHistory(context, c, s),
      icon: Icon(Icons.history_rounded, size: 20, color: tokens.mutedInk),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyController c = widget.controller;
    final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final bool isHomeTab = _navIndex == 0;
    final Color headerBg = isHomeTab
        ? tokens.wallHeaderColorFor(c.sceneState.skyPeriod)
        : tokens.skyBackdrop;

    return Scaffold(
      key: const Key('home-shell-page'),
      backgroundColor: isHomeTab
          ? tokens.wallHeaderColorFor(c.sceneState.skyPeriod)
          : tokens.skyBackdrop,
      appBar: AppBar(
        backgroundColor: headerBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Theme.of(context).colorScheme.primaryContainer
                    .withValues(alpha: 0.18),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primaryContainer
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Icon(
                _navIndex == 0
                    ? Icons.home_rounded
                    : _navIndex == 1
                    ? Icons.brush_rounded
                    : Icons.favorite_rounded,
                size: 18,
                color: tokens.blushPetal,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                _navIndex == 0
                    ? s.homeTab
                    : _navIndex == 1
                    ? s.navDrawing
                    : s.usTab,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              key: const Key('open-settings-button'),
              tooltip: s.settingsButtonTooltip,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => _openSettings(context),
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (c.isDeviceRevoked) _buildRevokedBanner(context, c, s, tokens),
          if (c.isOffline && !c.isDeviceRevoked)
            _buildOfflineBanner(context, s, tokens),
          Expanded(
            child: IndexedStack(
              index: _navIndex,
              children: <Widget>[
                _buildHomeTab(context, c, s, tokens),
                DrawingDashboardPage(
                  controller: c,
                  partnerLabel: c.partnerDisplayLabel ?? s.partnerFallbackName,
                ),
                _buildUsTab(context, c, s, tokens),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('ds2-bottom-nav'),
        selectedIndex: _navIndex,
        onDestinationSelected: (int index) => setState(() => _navIndex = index),
        destinations: <NavigationDestination>[
          NavigationDestination(
            icon: const Icon(Icons.cottage_outlined),
            selectedIcon: const Icon(Icons.cottage),
            label: s.homeTab,
          ),
          NavigationDestination(
            icon: const Icon(Icons.brush_outlined),
            selectedIcon: const Icon(Icons.brush_rounded),
            label: s.navDrawing,
          ),
          NavigationDestination(
            icon: const Icon(Icons.favorite_outline),
            selectedIcon: const Icon(Icons.favorite),
            label: s.usTab,
          ),
        ],
      ),
    );
  }

  Widget _buildRevokedBanner(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    return Material(
      key: const Key('revoked-device-banner'),
      color: tokens.offlineBannerSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.link_off,
                    size: 18,
                    color: tokens.offlineBannerInk,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.revokedDeviceBanner,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: tokens.offlineBannerInk),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                key: const Key('reset-revoked-device-button'),
                onPressed: c.busy ? null : c.unlinkCurrentDevice,
                child: Text(s.clearLocalSpaceButton),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineBanner(
    BuildContext context,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    return Material(
      key: const Key('offline-readonly-banner'),
      color: tokens.offlineBannerSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.cloud_off_outlined,
              size: 18,
              color: tokens.offlineBannerInk,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.offlineReadOnlyBanner,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.offlineBannerInk),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeTab(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    final LocalDeviceIdentity id = c.identity!;
    final bool canWrite =
        !c.busy &&
        !c.isOffline &&
        !c.isDeviceRevoked &&
        id.recoverySavedConfirmed;

    final SceneManifest? manifest = c.sceneManifest;
    final bool isWalllessHome = manifest != null && manifest.background == null;

    return DecoratedBox(
      key: const Key('home-wall-backdrop'),
      decoration: BoxDecoration(
        gradient: tokens.wallGradientFor(c.sceneState.skyPeriod),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints viewport) {
          final double viewportW = viewport.maxWidth;
          // Panoramic 4:3 framing: slightly wider than compact portrait phones for gentle horizontal pan.
          final double sceneWidth = isWalllessHome
              ? math.max(viewportW, math.min(viewportW * 1.18, 480.0))
              : math.max(0.0, viewportW - 32);
          final double baseSceneH = manifest == null
              ? 0.0
              : sceneWidth / manifest.numericAspectRatio;

          final Widget countdownSection = Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            child: Semantics(
              sortKey: const OrdinalSortKey(2),
              child: CountdownHomeCard(
                countdown: c.sceneState.homeCountdown,
                isCelebratory: c.sceneState.homeCountdownCelebratory,
                totalCountdowns: c.sceneState.countdowns.length,
                nowUtc: c.currentNowUtc,
                canWrite: canWrite,
                strings: s,
                onTapEmpty: () =>
                    _openCountdownEditor(c: c, s: s, canWrite: canWrite),
                onTapActive: (SharedCountdown item) => _openCountdownEditor(
                  c: c,
                  s: s,
                  canWrite: canWrite,
                  existing: item,
                ),
                onTapAll: () =>
                    _openCountdownList(c: c, s: s, canWrite: canWrite),
                loadCoverBytes: c.loadCountdownCoverBytes,
                peekCoverBytes: c.peekCountdownCoverBytes,
              ),
            ),
          );

          return RefreshIndicator(
            onRefresh: c.refreshSync,
            child: CustomScrollView(
              key: const Key('home-feed-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (c.shouldShowPushOptInPrompt)
                          _buildPushOptInCard(context, c, s, tokens),
                        if (c.shouldShowHomeUpdateBanner)
                          _buildHomeUpdateBanner(context, c, s, tokens),
                        Semantics(
                          sortKey: const OrdinalSortKey(0),
                          child: _buildDualStateThoughtCard(
                            context: context,
                            c: c,
                            s: s,
                            tokens: tokens,
                            canWrite: canWrite,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Semantics(
                          sortKey: const OrdinalSortKey(0.5),
                          button: true,
                          label: s.moodBarSemanticsLabel,
                          child: _buildHomeMoodBar(
                            context: context,
                            c: c,
                            s: s,
                            tokens: tokens,
                            canWrite: canWrite,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (manifest != null && isWalllessHome)
                  // Continuous parquet floor extends behind and beneath the S3-5 Countdown card (`F-06`, `S2-D02`, `S5-D01`).
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: LayoutBuilder(
                            builder:
                                (BuildContext context, BoxConstraints box) {
                                  final double extraFloorH = math.max(
                                    16.0,
                                    box.maxHeight - baseSceneH,
                                  );
                                  return SingleChildScrollView(
                                    key: const Key('home-scene-pan-scroll'),
                                    controller: _panController,
                                    scrollDirection: Axis.horizontal,
                                    physics: sceneWidth > viewportW
                                        ? const BouncingScrollPhysics()
                                        : const NeverScrollableScrollPhysics(),
                                    child: SizedBox(
                                      width: sceneWidth,
                                      child: HybridSceneCanvas(
                                        key: const Key('ds2-scene-canvas'),
                                        manifest: manifest,
                                        packAssetRoot: c.activePackAssetRoot,
                                        isFileSystem: c.activePackIsFileSystem,
                                        isNight: c.isNight,
                                        reduceMotion: c.reduceMotion,
                                        slotStates: c.sceneState.slotStates,
                                        activeMoods:
                                            c.sceneState.activeRoomMoods,
                                        overrides: c.assetOverrides,
                                        languageCode: c.languageCode,
                                        onActiveLayersResolved:
                                            c.activePackIsFileSystem
                                            ? _onActiveLayersResolved
                                            : null,
                                        expandFloorDownward: true,
                                        extraFloorHeight: extraFloorH,
                                        floorBaseColor: tokens.floorParquetBase,
                                        lightSendTrigger:
                                            c.thoughtSentEventSequence,
                                        onSlotTapped: (SceneSlot slot) =>
                                            _handleSceneSlotTap(
                                              slot,
                                              c,
                                              canWrite,
                                            ),
                                      ),
                                    ),
                                  );
                                },
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            SizedBox(height: baseSceneH),
                            countdownSection,
                          ],
                        ),
                      ],
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (manifest != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: HybridSceneCanvas(
                              key: const Key('ds2-scene-canvas'),
                              manifest: manifest,
                              packAssetRoot: c.activePackAssetRoot,
                              isFileSystem: c.activePackIsFileSystem,
                              isNight: c.isNight,
                              reduceMotion: c.reduceMotion,
                              slotStates: c.sceneState.slotStates,
                              activeMoods: c.sceneState.activeRoomMoods,
                              overrides: c.assetOverrides,
                              languageCode: c.languageCode,
                              onActiveLayersResolved: c.activePackIsFileSystem
                                  ? _onActiveLayersResolved
                                  : null,
                              lightSendTrigger: c.thoughtSentEventSequence,
                              onSlotTapped: (SceneSlot slot) =>
                                  _handleSceneSlotTap(slot, c, canWrite),
                            ),
                          ),
                        countdownSection,
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openCountdownEditor({
    required DeepSkyController c,
    required DeepSkyStrings s,
    required bool canWrite,
    SharedCountdown? existing,
  }) {
    showCountdownEditorSheet(
      context: context,
      initialCountdown: existing,
      nowLocal: c.currentNowLocal,
      canWrite: canWrite,
      strings: s,
      onPickCoverPhoto: c.pickCountdownCoverPhoto,
      onLoadCoverBytes: c.loadCountdownCoverBytes,
      peekCoverBytes: c.peekCountdownCoverBytes,
      onSave:
          ({
            String? existingCountdownId,
            required String title,
            required String emoji,
            String? location,
            required DateTime targetAtUtc,
            EncryptedBlobRef? existingCoverBlob,
            Uint8List? newCoverPhotoBytes,
            bool removeCoverPhoto = false,
            required List<CountdownTodoItem> todos,
            List<String> deletedTodoIds = const <String>[],
            required bool notifyPartner,
          }) async {
            await c.upsertCountdown(
              existingCountdownId: existingCountdownId,
              title: title,
              emoji: emoji,
              location: location,
              targetAtUtc: targetAtUtc,
              existingCoverBlob: existingCoverBlob,
              newCoverPhotoBytes: newCoverPhotoBytes,
              removeCoverPhoto: removeCoverPhoto,
              todos: todos,
              deletedTodoIds: deletedTodoIds,
              notifyPartner: notifyPartner,
            );
            return c.errorNotice == null;
          },
      onDelete: existing == null
          ? null
          : (SharedCountdown target) async {
              await c.deleteCountdown(target);
              return c.errorNotice == null;
            },
    );
  }

  void _openCountdownList({
    required DeepSkyController c,
    required DeepSkyStrings s,
    required bool canWrite,
  }) {
    showCountdownListSheet(
      context: context,
      upcomingCountdowns: c.sceneState.upcomingCountdowns,
      pastCountdowns: c.sceneState.pastCountdowns,
      nowUtc: c.currentNowUtc,
      canWrite: canWrite,
      strings: s,
      onCreateNew: () => _openCountdownEditor(c: c, s: s, canWrite: canWrite),
      onSelectCountdown: (SharedCountdown item) =>
          _openCountdownEditor(c: c, s: s, canWrite: canWrite, existing: item),
    );
  }

  void _handleSceneSlotTap(SceneSlot slot, DeepSkyController c, bool canWrite) {
    if (slot.id == 'floor_lamp') {
      final bool effectiveCanWrite =
          !c.busy &&
          !c.isOffline &&
          !c.isDeviceRevoked &&
          (c.identity?.recoverySavedConfirmed ?? false);
      final DeepSkyStrings s = DeepSkyStrings(c.languageCode);
      final CachedEventEntry? unseen = c.sceneState.unseenPartnerThought;
      final bool isReply = unseen != null;
      final Object? rawIncoming = unseen?.payload.body['note'];
      final String? incomingNote =
          rawIncoming is String && rawIncoming.trim().isNotEmpty
          ? rawIncoming.trim()
          : null;
      final String partnerName = c.partnerDisplayLabel ?? s.partnerFallbackName;

      showThoughtComposerSheet(
        context: context,
        isReply: isReply,
        partnerName: partnerName,
        incomingNote: incomingNote,
        canWrite: effectiveCanWrite,
        strings: s,
        onSend: (String? note) async {
          if (isReply) {
            await c.replyToPartnerThought(note: note);
          } else {
            await c.sendThinkingOfYou(note: note);
          }
          return c.errorNotice == null;
        },
      );
      return;
    }
    if (slot.id == 'couple_on_couch') {
      _openMoodComposer(context, c, DeepSkyStrings(c.languageCode), canWrite);
      return;
    }
    if (slot.id == 'pet') {
      c.togglePetOverride();
    }
  }

  Future<void> _openMoodComposer(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    bool canWrite,
  ) {
    final bool effectiveCanWrite =
        canWrite &&
        !c.busy &&
        !c.isOffline &&
        !c.isDeviceRevoked &&
        (c.identity?.recoverySavedConfirmed ?? false);
    final String partnerName = c.partnerDisplayLabel ?? s.partnerFallbackName;
    return showMoodComposerSheet(
      context: context,
      myTodayMood: c.sceneState.myTodayMood,
      partnerTodayMood: c.sceneState.partnerTodayMood,
      partnerName: partnerName,
      nowUtc: c.nowUtc,
      canWrite: effectiveCanWrite,
      reduceMotion: c.reduceMotion,
      strings: s,
      onSave:
          ({
            MoodPreset? preset,
            String? customEmoji,
            String? customLabel,
          }) async {
            await c.setMoodOfTheDay(
              preset: preset,
              customEmoji: customEmoji,
              customLabel: customLabel,
            );
            return c.errorNotice == null;
          },
    );
  }

  Widget _buildHomeMoodBar({
    required BuildContext context,
    required DeepSkyController c,
    required DeepSkyStrings s,
    required DeepSkyTokens tokens,
    required bool canWrite,
  }) {
    final SharedMoodArtifact? myMood = c.sceneState.myTodayMood;
    final SharedMoodArtifact? partnerMood = c.sceneState.partnerTodayMood;
    final String partnerName = c.partnerDisplayLabel ?? s.partnerFallbackName;
    final String partnerInitial = partnerName.trim().isNotEmpty
        ? partnerName.trim().substring(0, 1).toUpperCase()
        : 'P';
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextStyle baseStyle =
        Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 13);

    Widget leadingBadge;
    if (partnerMood != null) {
      leadingBadge = Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.primaryContainer.withValues(alpha: 0.2),
        ),
        alignment: Alignment.center,
        child: Text(
          partnerInitial,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: tokens.blushPetal, fontWeight: FontWeight.w700),
        ),
      );
    } else if (myMood != null) {
      leadingBadge = Text(myMood.emoji, style: const TextStyle(fontSize: 16));
    } else {
      leadingBadge = Icon(
        Icons.spa_outlined,
        size: 18,
        color: tokens.blushPetal,
      );
    }

    final List<Widget> inlinePieces;
    if (partnerMood != null && myMood != null) {
      inlinePieces = <Widget>[
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: '$partnerName: ',
                style: baseStyle.copyWith(color: scheme.onSurface),
              ),
              TextSpan(
                text:
                    '${partnerMood.resolvedLabel(s.languageCode)} ${partnerMood.emoji}',
                style: baseStyle.copyWith(
                  color: tokens.blushPetal,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Text('•', style: baseStyle.copyWith(color: tokens.mutedInk)),
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: '${s.moodBarSelfCompactPrefix} ',
                style: baseStyle.copyWith(color: tokens.mutedInk),
              ),
              TextSpan(
                text: '${myMood.resolvedLabel(s.languageCode)} ${myMood.emoji}',
                style: baseStyle.copyWith(
                  color: tokens.accentText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ];
    } else if (partnerMood != null) {
      inlinePieces = <Widget>[
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: '$partnerName: ',
                style: baseStyle.copyWith(color: scheme.onSurface),
              ),
              TextSpan(
                text:
                    '${partnerMood.resolvedLabel(s.languageCode)} ${partnerMood.emoji}',
                style: baseStyle.copyWith(
                  color: tokens.blushPetal,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Text('•', style: baseStyle.copyWith(color: tokens.mutedInk)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.edit_note_rounded, size: 15, color: tokens.amberGlow),
            const SizedBox(width: 4),
            Text(
              s.moodBarActionForYours,
              style: baseStyle.copyWith(
                color: tokens.accentText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ];
    } else if (myMood != null) {
      inlinePieces = <Widget>[
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: '${s.moodBarSelfTodayPrefix} ',
                style: baseStyle.copyWith(color: scheme.onSurface),
              ),
              TextSpan(
                text: '${myMood.resolvedLabel(s.languageCode)} ${myMood.emoji}',
                style: baseStyle.copyWith(
                  color: tokens.accentText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Text('•', style: baseStyle.copyWith(color: tokens.mutedInk)),
        Text(
          s.moodBarActionUpdate,
          style: baseStyle.copyWith(color: tokens.mutedInk),
        ),
      ];
    } else {
      inlinePieces = <Widget>[
        Text(
          s.moodBarPromptEmpty,
          style: baseStyle.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text('•', style: baseStyle.copyWith(color: tokens.mutedInk)),
        Text(
          s.moodBarActionChoose,
          style: baseStyle.copyWith(color: tokens.accentText),
        ),
      ];
    }

    return Material(
      color: tokens.elevatedSurface.withValues(alpha: 0.84),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusMd),
        side: BorderSide(
          color: scheme.primaryContainer.withValues(alpha: 0.22),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('home-mood-bar'),
        onTap: () => _openMoodComposer(context, c, s, canWrite),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: <Widget>[
                leadingBadge,
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: inlinePieces,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: tokens.blushPetal,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeUpdateBanner(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    final update = c.availableUpdate!;
    final String channelLabel = c.updateChannel.localizedLabel(c.languageCode);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        key: const Key('home-update-banner'),
        color: tokens.cardSurface.withValues(alpha: 0.94),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DeepSkyTheme.radiusXl),
          side: BorderSide(color: tokens.cardBorder.withValues(alpha: 0.4)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.system_update_outlined,
                      color: tokens.calmAccent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          s.homeUpdateBannerTitle(update.versionName),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.homeUpdateBannerSubtitle(channelLabel),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('dismiss-home-update-banner-button'),
                    tooltip: s.homeUpdateBannerDismissTooltip,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: c.busy ? null : c.dismissHomeUpdateBanner,
                    icon: Icon(Icons.close_rounded, color: tokens.mutedInk),
                  ),
                ],
              ),
              if (c.updateDownloadProgress != null) ...<Widget>[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: c.updateDownloadProgress),
                const SizedBox(height: 4),
                Text(
                  s.updateDownloadProgress(
                    (c.updateDownloadProgress! * 100).round(),
                  ),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
              ],
              if (c.updateFeedback != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  c.updateFeedback!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  key: const Key('home-update-install-button'),
                  onPressed: c.busy
                      ? null
                      : () => c.downloadAndInstallUpdate(
                          source: c.defaultUpdateSource,
                        ),
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: Text(s.homeUpdateBannerAction),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Adaptive top "Ti penso" card (`F-03`, `DD-04`, `S2-D05`, `S2-APP-03`):
  /// - State A: unseen partner thought `< 6h` -> `"<Partner> ti ha pensato"` + optional reply note + `♥ Ricambia`.
  /// - State B: brief confirmation banner (`"Pensiero inviato"`) replacing the composer after sending.
  /// - State C: calm default -> quick-send `"Ti penso"` with optional short note.
  Widget _buildDualStateThoughtCard({
    required BuildContext context,
    required DeepSkyController c,
    required DeepSkyStrings s,
    required DeepSkyTokens tokens,
    required bool canWrite,
  }) {
    final CachedEventEntry? unseenThought = c.sceneState.unseenPartnerThought;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool compactStacked =
        MediaQuery.textScalerOf(context).scale(14) > 18 ||
        MediaQuery.sizeOf(context).width < 340;
    final String partnerName = c.partnerDisplayLabel ?? s.partnerFallbackName;

    final Widget activeCard;
    if (unseenThought != null) {
      final Object? rawNote = unseenThought.payload.body['note'];
      final String? note = rawNote is String && rawNote.trim().isNotEmpty
          ? rawNote.trim()
          : null;
      final Duration elapsed = widget.controller.nowUtc.difference(
        unseenThought.payload.createdAtClient.toUtc(),
      );
      final Duration safeElapsed = elapsed.isNegative ? Duration.zero : elapsed;

      activeCard = KeyedSubtree(
        key: const ValueKey<String>('thought-card-received'),
        child: Container(
          key: const Key('ds2-status-card'),
          decoration: BoxDecoration(
            color: tokens.cardSurface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(DeepSkyTheme.radiusXl),
            border: Border.all(
              color: scheme.primaryContainer.withValues(alpha: 0.32),
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        DeepSkyTheme.radiusLg,
                      ),
                      color: scheme.primaryContainer.withValues(alpha: 0.2),
                      border: Border.all(
                        color: scheme.primaryContainer.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(
                      Icons.volunteer_activism_rounded,
                      color: tokens.blushPetal,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          s.partnerThoughtOfYouTitle(partnerName),
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.thoughtRelativeCaption(safeElapsed),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                      ],
                    ),
                  ),
                  _buildThoughtHistoryButton(context, c, s, tokens),
                ],
              ),
              if (note != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceHigh.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(DeepSkyTheme.radiusMd),
                  ),
                  child: Text(
                    '“$note”',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              _buildThoughtComposer(
                compactStacked: compactStacked,
                fieldKey: const Key('reply-thought-note-field'),
                buttonKey: const Key('reply-thought-button'),
                controller: _replyNoteController,
                focusNode: _replyNoteFocusNode,
                hintText: s.replyThoughtNoteHint,
                buttonLabel: s.replyThoughtButton,
                canWrite: canWrite,
                onSubmit: () => _submitReplyThought(c),
              ),
              if (c.errorNotice != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(c.errorNotice!, style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      );
    } else if (c.showThoughtSentBanner) {
      final String? sentNote = c.lastSentThoughtNote;
      activeCard = KeyedSubtree(
        key: const ValueKey<String>('thought-card-sent'),
        child: Container(
          key: const Key('ds2-status-card'),
          decoration: BoxDecoration(
            color: tokens.cardSurface.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(DeepSkyTheme.radiusXl),
            border: Border.all(color: tokens.warmGlow.withValues(alpha: 0.42)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
          child: Column(
            key: const Key('thought-sent-banner'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        DeepSkyTheme.radiusLg,
                      ),
                      color: tokens.warmGlow.withValues(alpha: 0.16),
                      border: Border.all(
                        color: tokens.warmGlow.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(
                      Icons.favorite_rounded,
                      color: tokens.warmGlow,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          s.thoughtSentBannerTitle,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.thoughtSentBannerSubtitle(partnerName),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('dismiss-thought-sent-button'),
                    tooltip: s.thoughtSentBannerCloseTooltip,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: c.dismissThoughtSentBanner,
                    icon: Icon(Icons.close_rounded, color: tokens.mutedInk),
                  ),
                ],
              ),
              if (sentNote != null) ...<Widget>[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceHigh.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(
                        DeepSkyTheme.radiusMd,
                      ),
                    ),
                    child: Text(
                      '“$sentNote”',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      // State C: Default calm Home quick-send "Ti penso" card
      activeCard = KeyedSubtree(
        key: const ValueKey<String>('thought-card-compose'),
        child: Container(
          key: const Key('ds2-status-card'),
          decoration: BoxDecoration(
            color: tokens.cardSurface.withValues(alpha: 0.90),
            borderRadius: BorderRadius.circular(DeepSkyTheme.radiusXl),
            border: Border.all(
              color: tokens.cardBorder.withValues(alpha: 0.35),
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            key: const Key('ds2-thought-action-card'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.favorite_border_rounded, color: tokens.blushPetal),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.quickThoughtTitle,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  _buildThoughtHistoryButton(context, c, s, tokens),
                ],
              ),
              const SizedBox(height: 10),
              _buildThoughtComposer(
                compactStacked: compactStacked,
                fieldKey: const Key('thought-note-field'),
                buttonKey: const Key('send-thought-button'),
                controller: _noteController,
                focusNode: _noteFocusNode,
                hintText: s.thoughtNoteHint,
                buttonLabel: s.sendThoughtLabel,
                canWrite: canWrite,
                onSubmit: () => _submitQuickThought(c),
              ),
              if (c.errorNotice != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(c.errorNotice!, style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: c.reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 240),
      child: activeCard,
    );
  }

  Widget _buildThoughtComposer({
    required bool compactStacked,
    required Key fieldKey,
    required Key buttonKey,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hintText,
    required String buttonLabel,
    required bool canWrite,
    required VoidCallback onSubmit,
  }) {
    final Widget field = TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      enabled: canWrite,
      maxLength: 140,
      textInputAction: TextInputAction.send,
      onSubmitted: canWrite ? (_) => onSubmit() : null,
      decoration: InputDecoration(
        hintText: hintText,
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
    final Widget button = FilledButton.icon(
      key: buttonKey,
      onPressed: canWrite ? onSubmit : null,
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      icon: const Icon(Icons.favorite_rounded, size: 16),
      label: Text(buttonLabel),
    );

    if (compactStacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[field, const SizedBox(height: 8), button],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: field),
        const SizedBox(width: 8),
        button,
      ],
    );
  }

  Future<void> _submitQuickThought(DeepSkyController c) async {
    final String note = _noteController.text;
    await c.sendThinkingOfYou(note: note);
    if (c.errorNotice == null) {
      _noteController.clear();
    }
  }

  Future<void> _submitReplyThought(DeepSkyController c) async {
    final String note = _replyNoteController.text;
    await c.replyToPartnerThought(note: note);
    if (c.errorNotice == null) {
      _replyNoteController.clear();
    }
  }

  Widget _buildPushOptInCard(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        key: const Key('push-optin-card'),
        color: tokens.cardSurface.withValues(alpha: 0.94),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    Icons.notifications_active_outlined,
                    size: 20,
                    color: tokens.calmAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.pushPromptTitle,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                s.pushPromptBody,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.mutedInk),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.tonal(
                    key: const Key('push-optin-enable-button'),
                    onPressed: c.busy ? null : c.enableRuntimePush,
                    child: Text(s.pushPromptEnableButton),
                  ),
                  TextButton(
                    key: const Key('push-optin-later-button'),
                    onPressed: c.busy ? null : c.dismissPushPrompt,
                    child: Text(s.pushPromptLaterButton),
                  ),
                ],
              ),
              if (c.pushFeedback != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  c.pushFeedback!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: c.pushFeedbackIsError
                        ? Theme.of(context).colorScheme.error
                        : tokens.calmAccent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUsTab(
    BuildContext context,
    DeepSkyController c,
    DeepSkyStrings s,
    DeepSkyTokens tokens,
  ) {
    final LocalDeviceIdentity id = c.identity!;
    final bool canMutateServer = !c.busy && !c.isOffline && !c.isDeviceRevoked;
    final String partnerLabel =
        c.partnerDisplayLabel ?? s.spaceSetupPreviewPartnerFallback;

    return ListView(
      key: const Key('us-tab-list'),
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.favorite_rounded, color: tokens.blushPetal),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${id.deviceLabel} & $partnerLabel',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      key: const Key('refresh-sync-button'),
                      tooltip: s.usSyncNowButton,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: c.busy ? null : c.refreshSync,
                      icon: const Icon(Icons.sync_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'ID: ${id.coupleId}',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
                const SizedBox(height: 12),
                if (c.needsMemberSlotFallback) ...<Widget>[
                  Container(
                    key: const Key('member-slot-fallback-card'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.surfaceHigh.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(
                        DeepSkyTheme.radiusLg,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          s.memberSlotFallbackTitle,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.memberSlotFallbackBody,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            for (final String slot in <String>['A', 'B'])
                              OutlinedButton(
                                key: Key('fallback-assign-slot-$slot'),
                                onPressed: canMutateServer
                                    ? () => c.assignOwnMemberSlot(slot)
                                    : null,
                                child: Text(
                                  s.spaceSetupSlotOption(
                                    _labelForSlot(c, slot),
                                    slot,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        for (final String slot in <String>['A', 'B'])
                          if (c.slotConflictLabel(
                                slot,
                                c.identity?.deviceLabel ?? '',
                              ) !=
                              null) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              s.memberSlotConflictWarning(
                                c.slotConflictLabel(
                                  slot,
                                  c.identity?.deviceLabel ?? '',
                                )!,
                              ),
                              key: Key('fallback-slot-conflict-warning-$slot'),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: tokens.mutedInk),
                            ),
                          ],
                      ],
                    ),
                  ),
                ],
                if (c.activeInvite == null &&
                    id.memberSlot != null) ...<Widget>[
                  Text(
                    s.enrollmentTargetTitle,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: tokens.mutedInk),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      ChoiceChip(
                        key: const Key('enrollment-target-self'),
                        label: Text(s.enrollmentTargetMyPhone),
                        selected:
                            (_enrollmentTargetSlot ?? id.memberSlot!) ==
                            id.memberSlot!,
                        onSelected: canMutateServer
                            ? (_) => setState(
                                () => _enrollmentTargetSlot = id.memberSlot!,
                              )
                            : null,
                      ),
                      ChoiceChip(
                        key: const Key('enrollment-target-partner'),
                        label: Text(
                          s.enrollmentTargetPartnerPhone(partnerLabel),
                        ),
                        selected:
                            (_enrollmentTargetSlot ?? id.memberSlot!) ==
                            (id.memberSlot == 'A' ? 'B' : 'A'),
                        onSelected: canMutateServer
                            ? (_) => setState(
                                () => _enrollmentTargetSlot =
                                    id.memberSlot == 'A' ? 'B' : 'A',
                              )
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                FilledButton.tonalIcon(
                  key: const Key('create-enrollment-invite-button'),
                  onPressed: canMutateServer
                      ? () => c.createEnrollmentInvite(
                          targetMemberSlot:
                              _enrollmentTargetSlot ?? id.memberSlot,
                        )
                      : null,
                  icon: const Icon(Icons.devices),
                  label: Text(
                    c.languageCode == 'it'
                        ? 'Aggiungi un altro telefono'
                        : 'Add another phone',
                  ),
                ),
                if (c.activeInvite != null) ...<Widget>[
                  const SizedBox(height: 12),
                  InviteVerificationSection(
                    invite: c.activeInvite!,
                    serverUrl: id.serverUrl,
                    sasCode: c.activeSasCode,
                    acceptedDeviceLabel: c.activeInviteStatus?.acceptedLabel,
                    busy: !canMutateServer,
                    onPoll: c.pollActiveInvite,
                    onAutoPoll: c.pollActiveInviteSilently,
                    autoPollInterval: c.inviteAutoPollInterval,
                    onConfirmSas: c.confirmSasAndDeliverRootKey,
                    onCancel: c.cancelActiveInvite,
                    onSecureScreenChanged: c.setSecureScreen,
                    tokenLabelPrefix: 'Invito nuovo telefono',
                    waitingStatusLabel: s.waitingForNewDeviceAutoDetect,
                    pollButtonLabel: s.checkPartnerJoinedButton,
                    confirmButtonLabel:
                        'Il codice coincide · Completa arruolamento',
                    tokenKey: const Key('enroll-invite-token'),
                    pollButtonKey: const Key('enroll-poll-invite-button'),
                    sasCodeKey: const Key('enroll-sas-code'),
                    confirmButtonKey: const Key('enroll-confirm-sas-button'),
                  ),
                ],
                if (c.statusNotice != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    c.statusNotice!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: tokens.calmAccent),
                  ),
                ],
                if (c.errorNotice != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    c.errorNotice!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.devicesSectionTitle(c.devices.length),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                for (final DeviceSummary dev in c.devices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(dev.label),
                    subtitle: Text(
                      dev.revokedAt != null
                          ? s.deviceStatusRevoked
                          : (dev.deviceId == id.deviceId
                                ? s.deviceStatusThisPhone
                                : s.deviceStatusActive),
                    ),
                    trailing:
                        (dev.deviceId != id.deviceId && dev.revokedAt == null)
                        ? TextButton(
                            key: Key('revoke-device-${dev.deviceId}'),
                            onPressed: canMutateServer
                                ? () => _confirmActionDialog(
                                    context: context,
                                    title: s.revokeDialogTitle,
                                    body: s.revokeDialogBody(dev.label),
                                    cancelLabel: s.cancel,
                                    confirmLabel: s.revokeDialogConfirm,
                                    confirmKey: Key(
                                      'confirm-revoke-${dev.deviceId}',
                                    ),
                                    onConfirm: () =>
                                        c.revokeDevice(dev.deviceId),
                                  )
                                : null,
                            child: Text(s.revokeDeviceAction),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('unlink-device-button'),
          onPressed: c.busy
              ? null
              : (c.isDeviceRevoked
                    ? c.unlinkCurrentDevice
                    : () => _confirmActionDialog(
                        context: context,
                        title: s.unlinkDialogTitle,
                        body: c.isOffline
                            ? s.unlinkDialogBodyOffline
                            : s.unlinkDialogBodyOnline,
                        cancelLabel: s.cancel,
                        confirmLabel: s.unlinkDialogConfirm,
                        confirmKey: const Key('confirm-unlink-device-button'),
                        onConfirm: c.unlinkCurrentDevice,
                      )),
          icon: const Icon(Icons.phonelink_erase_outlined),
          label: Text(s.unlinkThisDeviceButton),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const Key('unpair-couple-button'),
          onPressed: canMutateServer
              ? () => _confirmActionDialog(
                  context: context,
                  title: s.unpairDialogTitle,
                  body: s.unpairDialogBody,
                  cancelLabel: s.cancel,
                  confirmLabel: s.unpairDialogConfirm,
                  confirmKey: const Key('confirm-unpair-couple-button'),
                  onConfirm: c.unpairCouple,
                )
              : null,
          icon: const Icon(Icons.link_off),
          label: Text(s.unpairCoupleButton),
        ),
      ],
    );
  }

  Future<void> _confirmActionDialog({
    required BuildContext context,
    required String title,
    required String body,
    required String cancelLabel,
    required String confirmLabel,
    required Key confirmKey,
    required Future<void> Function() onConfirm,
  }) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await onConfirm();
    }
  }

  static String _labelForSlot(DeepSkyController c, String slot) {
    for (final DeviceSummary dev in c.devices) {
      if (dev.memberSlot == slot &&
          dev.revokedAt == null &&
          dev.label.trim().isNotEmpty) {
        return dev.label.trim();
      }
    }
    return '';
  }
}
