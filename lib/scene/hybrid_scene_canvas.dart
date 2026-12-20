import 'dart:io';
import 'dart:math' as math;

import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/asset_override_registry.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:deep_sky/scene/scene_manifest.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Renders a layered [SceneManifest] room with level-1 declarative animations,
/// reduce-motion compliance, normalized touch hit-testing, accessibility semantics,
/// bounded image decoding, and explicit sky-variant cache eviction (`SP-04`, `ADR-0007`, `S2-APP-03`).
///
/// Supports both APK-bundled assets (`isFileSystem: false`) and verified file-system
/// content packs (`isFileSystem: true`). When `manifest.background == null`, transparent
/// PNG slots render directly over the dynamic wall-backdrop of the Home screen without
/// opaque borders or vignette boxes (`S2-D02`).
class HybridSceneCanvas extends StatefulWidget {
  const HybridSceneCanvas({
    super.key,
    required this.manifest,
    required this.packAssetRoot,
    this.isFileSystem = false,
    this.isNight = false,
    this.reduceMotion = false,
    this.slotStates = const <String, String>{},
    this.activeMoods = const <SharedMoodArtifact>[],
    this.moodRandomSeed,
    this.overrides = const AssetOverrideRegistry(),
    this.languageCode = 'it',
    this.onSlotTapped,
    this.expandFloorDownward = false,
    this.extraFloorHeight = 0.0,
    this.floorBaseColor,
    this.onActiveLayersResolved,
    this.lightSendTrigger = 0,
  });

  final SceneManifest manifest;
  final String packAssetRoot;
  final bool isFileSystem;
  final bool isNight;
  final bool reduceMotion;
  final Map<String, String> slotStates;
  final List<SharedMoodArtifact> activeMoods;
  final int? moodRandomSeed;
  final AssetOverrideRegistry overrides;
  final String languageCode;
  final void Function(SceneSlot slot)? onSlotTapped;

  /// When true (`S3-2` Home), extends the `floor` slot seamlessly downward below
  /// the logical scene bounds so the floor continues to the bottom of the screen.
  final bool expandFloorDownward;
  final double extraFloorHeight;
  final Color? floorBaseColor;

  /// Incremented when a "Thinking of you" is sent to trigger the 3-phase
  /// "sending the light" animation toward the window (`S2-D10`, `S3-APP-02`).
  final int lightSendTrigger;

  /// Called once, after the first frame, when every active image provider that this canvas
  /// actually renders (background plus current slot-state layers, including the `ResizeImage`
  /// wrappers, so the shared bounded-decode cache entries are reused, `ADR-0007`) has either
  /// decoded (`allOk == true`) or failed (`allOk == false`). With no layers it reports `true`.
  /// Used by Home to reset the pack boot counter only once the pack really rendered (`IR-03`).
  final void Function(bool allOk)? onActiveLayersResolved;

  static ImageProvider _buildProvider({
    required String packAssetRoot,
    required String relativeAsset,
    required bool isFileSystem,
  }) {
    final String cleanRel = relativeAsset.replaceAll(RegExp(r'^/+'), '');
    if (isFileSystem) {
      final String fullPath = <String>[
        packAssetRoot.replaceAll(RegExp(r'[/\\]+$'), ''),
        ...cleanRel.split('/'),
      ].join(Platform.pathSeparator);
      return FileImage(File(fullPath));
    }
    final String root = packAssetRoot.replaceAll(RegExp(r'/+$'), '');
    return AssetImage('$root/$cleanRel');
  }

  @override
  State<HybridSceneCanvas> createState() => _HybridSceneCanvasState();
}

class _HybridSceneCanvasState extends State<HybridSceneCanvas>
    with TickerProviderStateMixin {
  final Map<String, ImageProvider> _activeSkyProviders =
      <String, ImageProvider>{};

  /// Providers handed to `Image` widgets in the latest build (`IR-03`).
  final List<ImageProvider> _renderedProviders = <ImageProvider>[];
  final List<(ImageStream, ImageStreamListener)> _resolveListeners =
      <(ImageStream, ImageStreamListener)>[];
  bool _layersReported = false;
  late final AnimationController _lightSendController;
  late final AnimationController _moodDriftController;
  late final math.Random _rng;
  final List<_MoodParticleState> _moodParticles = <_MoodParticleState>[];

  @override
  void initState() {
    super.initState();
    _rng = widget.moodRandomSeed != null
        ? math.Random(widget.moodRandomSeed)
        : math.Random();
    _lightSendController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1400),
        )..addStatusListener((AnimationStatus status) {
          if ((status == AnimationStatus.completed ||
                  status == AnimationStatus.dismissed) &&
              mounted) {
            setState(() {});
          }
        });
    _moodDriftController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )..addListener(_onMoodTick);
    _rebuildMoodParticles();
    if (widget.onActiveLayersResolved != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _watchActiveLayers());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMoodDriftPlayback();
  }

  @override
  void dispose() {
    _lightSendController.dispose();
    _moodDriftController.dispose();
    _detachResolveListeners();
    super.dispose();
  }

  void _detachResolveListeners() {
    for (final (ImageStream stream, ImageStreamListener listener)
        in _resolveListeners) {
      stream.removeListener(listener);
    }
    _resolveListeners.clear();
  }

  /// Resolves the very providers that were rendered (no extra full-size precache, `ADR-0007`)
  /// and reports once whether all of them decoded (`IR-03`).
  void _watchActiveLayers() {
    if (!mounted || _layersReported) {
      return;
    }
    final void Function(bool allOk)? callback = widget.onActiveLayersResolved;
    if (callback == null) {
      return;
    }
    final List<ImageProvider> providers = List<ImageProvider>.of(
      _renderedProviders,
    );
    void report(bool allOk) {
      if (_layersReported) {
        return;
      }
      _layersReported = true;
      _detachResolveListeners();
      callback(allOk);
    }

    if (providers.isEmpty) {
      report(true);
      return;
    }
    final ImageConfiguration config = createLocalImageConfiguration(context);
    int pending = providers.length;
    bool failed = false;
    void settle() {
      pending--;
      if (pending == 0) {
        report(!failed);
      }
    }

    for (final ImageProvider provider in providers) {
      final ImageStream stream = provider.resolve(config);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo _, bool _) => settle(),
        onError: (Object _, StackTrace? _) {
          failed = true;
          settle();
        },
      );
      _resolveListeners.add((stream, listener));
      stream.addListener(listener);
    }
  }

  @override
  void didUpdateWidget(covariant HybridSceneCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String? oldWindowState = oldWidget.slotStates['window'];
    final String? newWindowState = widget.slotStates['window'];
    final bool packChanged =
        oldWidget.packAssetRoot != widget.packAssetRoot ||
        oldWidget.isFileSystem != widget.isFileSystem ||
        oldWidget.manifest.packVersion != widget.manifest.packVersion;

    // ADR-0007: evict outgoing window sky variant immediately so only one sky
    // variant stays decoded in RAM at a time.
    if (packChanged || oldWindowState != newWindowState) {
      for (final ImageProvider provider in _activeSkyProviders.values) {
        provider.evict();
      }
      _activeSkyProviders.clear();
    }

    final bool disableAnimations =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    if (disableAnimations && _lightSendController.isAnimating) {
      _lightSendController.reset();
    } else if (widget.lightSendTrigger > oldWidget.lightSendTrigger &&
        !disableAnimations) {
      _lightSendController.forward(from: 0.0);
    }
    if (!_sameMoodEmojis(oldWidget.activeMoods, widget.activeMoods)) {
      _rebuildMoodParticles();
    }
    _syncMoodDriftPlayback();
  }

  static bool _sameMoodEmojis(
    List<SharedMoodArtifact> a,
    List<SharedMoodArtifact> b,
  ) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i].emoji != b[i].emoji) {
        return false;
      }
    }
    return true;
  }

  void _rebuildMoodParticles() {
    _moodParticles.clear();
    if (widget.activeMoods.isEmpty) {
      return;
    }
    const int particleCount = 4;
    final List<int> moodIndices = widget.activeMoods.length >= 2
        ? (<int>[0, 0, 1, 1]..shuffle(_rng))
        : <int>[0, 0, 0, 0];
    final List<double> xSlots = <double>[-0.18, -0.06, 0.06, 0.18]
      ..shuffle(_rng);
    for (int i = 0; i < particleCount; i++) {
      final double phaseJitter = (_rng.nextDouble() - 0.5) * 0.06;
      final double phaseOffset = (i / particleCount + phaseJitter + 1.0) % 1.0;
      final double xJitter = (_rng.nextDouble() - 0.5) * 0.07;
      _moodParticles.add(
        _MoodParticleState(
          phaseOffset: phaseOffset,
          xOffsetFrac: (xSlots[i] + xJitter).clamp(-0.22, 0.22),
          yStartFrac: 0.08 + _rng.nextDouble() * 0.14,
          baseFontSize: 16.8 + _rng.nextDouble() * 3.6,
          swayPhase: _rng.nextDouble() * 2.0 * math.pi,
          swayDir: _rng.nextBool() ? 1.0 : -1.0,
          moodIndex: moodIndices[i],
          lastT: (_moodDriftController.value + phaseOffset) % 1.0,
        ),
      );
    }
  }

  void _onMoodTick() {
    final int moodCount = widget.activeMoods.length;
    if (moodCount == 0 || _moodParticles.isEmpty) {
      return;
    }
    for (int i = 0; i < _moodParticles.length; i++) {
      final _MoodParticleState p = _moodParticles[i];
      final double t = (_moodDriftController.value + p.phaseOffset) % 1.0;
      if (t < p.lastT) {
        p.xOffsetFrac = -0.22 + _rng.nextDouble() * 0.44;
        p.yStartFrac = 0.08 + _rng.nextDouble() * 0.14;
        p.baseFontSize = 16.8 + _rng.nextDouble() * 3.6;
        p.swayPhase = _rng.nextDouble() * 2.0 * math.pi;
        p.swayDir = _rng.nextBool() ? 1.0 : -1.0;
        if (moodCount >= 2) {
          final int firstOther =
              _moodParticles[(i + 1) % _moodParticles.length].moodIndex;
          final bool allOthersSame = _moodParticles
              .asMap()
              .entries
              .where((MapEntry<int, _MoodParticleState> e) => e.key != i)
              .every(
                (MapEntry<int, _MoodParticleState> e) =>
                    e.value.moodIndex == firstOther,
              );
          if (allOthersSame) {
            p.moodIndex = (firstOther + 1) % moodCount;
          } else {
            p.moodIndex = _rng.nextInt(moodCount);
          }
        } else {
          p.moodIndex = 0;
        }
      }
      p.lastT = t;
    }
  }

  void _syncMoodDriftPlayback() {
    final bool disableAnimations =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    if (widget.activeMoods.isNotEmpty && !disableAnimations) {
      if (!_moodDriftController.isAnimating) {
        _moodDriftController.repeat();
      }
    } else if (_moodDriftController.isAnimating ||
        _moodDriftController.value != 0.0) {
      _moodDriftController.stop();
      _moodDriftController.value = 0.0;
    }
  }

  ImageProvider _resolveLayerProvider({
    required SceneSlot slot,
    required SceneLayer layer,
    required int? cacheWidth,
    required int? cacheHeight,
  }) {
    final String resolvedAsset = widget.overrides.resolveAsset(slot.id, layer);
    final ImageProvider base = HybridSceneCanvas._buildProvider(
      packAssetRoot: widget.packAssetRoot,
      relativeAsset: resolvedAsset,
      isFileSystem: widget.isFileSystem,
    );
    // Always preserve intrinsic PNG aspect ratio when downscaling to slot bounds
    // (`policy: ResizeImagePolicy.fit`): default `exact` would squash portrait
    // assets like the 3:4 window into a square on smaller screens/lower DPRs.
    final ImageProvider sized = (cacheWidth != null || cacheHeight != null)
        ? ResizeImage(
            base,
            width: cacheWidth,
            height: cacheHeight,
            policy: ResizeImagePolicy.fit,
          )
        : base;
    if (slot.id == 'window' && layer.id.startsWith('sky')) {
      _activeSkyProviders['${slot.id}:${layer.id}'] = sized;
    }
    return sized;
  }

  String _resolveSlotStateKey(SceneSlot slot) {
    final String? requested = widget.slotStates[slot.id];
    if (requested != null && slot.states.containsKey(requested)) {
      return requested;
    }
    // Legacy compatibility: if a pilot pack's window only defines calm/lit
    // and floor_lamp is lit, light the legacy window.
    if (slot.id == 'window' &&
        widget.slotStates['floor_lamp'] == 'lit' &&
        slot.states.containsKey('lit')) {
      return 'lit';
    }
    return slot.defaultState;
  }

  List<SceneLayer> _resolveSlotLayers(
    SceneSlot slot, [
    String? resolvedStateKey,
  ]) {
    final String stateKey = resolvedStateKey ?? _resolveSlotStateKey(slot);
    return slot.states[stateKey] ??
        slot.states[slot.defaultState] ??
        const <SceneLayer>[];
  }

  @override
  Widget build(BuildContext context) {
    final bool disableAnimations =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final double dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);

    final List<SceneSlot> sortedSlots = List<SceneSlot>.from(
      widget.manifest.slots,
    )..sort((SceneSlot a, SceneSlot b) => a.zIndex.compareTo(b.zIndex));
    final bool hasCouchSlot = sortedSlots.any(
      (SceneSlot slot) => slot.id == 'couch',
    );

    final SceneBackground? bg = widget.manifest.background;
    final bool hasOpaqueBackground = bg != null;
    final ImageProvider? rawBgProvider = bg == null
        ? null
        : HybridSceneCanvas._buildProvider(
            packAssetRoot: widget.packAssetRoot,
            relativeAsset: widget.isNight ? bg.nightAsset : bg.dayAsset,
            isFileSystem: widget.isFileSystem,
          );

    final double extraFloor = widget.expandFloorDownward
        ? math.max(0.0, widget.extraFloorHeight)
        : 0.0;

    Widget canvas = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double sceneW = constraints.maxWidth;
        final double sceneH = sceneW / widget.manifest.numericAspectRatio;
        final double totalH = sceneH + extraFloor;
        _renderedProviders.clear();
        final ImageProvider? bgProvider = rawBgProvider == null
            ? null
            : ResizeImage.resizeIfNeeded(
                (sceneW * dpr).round().clamp(64, 1600),
                null,
                rawBgProvider,
              );
        if (bgProvider != null) {
          _renderedProviders.add(bgProvider);
        }

        return SizedBox(
          width: sceneW,
          height: totalH,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              if (bgProvider != null)
                Positioned(
                  left: 0,
                  top: 0,
                  width: sceneW,
                  height: sceneH,
                  child: Image(
                    image: bgProvider,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                ),

              // Continuous warm parquet continuation beneath floor.png on tall displays (`S2-D02`)
              if (widget.expandFloorDownward)
                for (final SceneSlot slot in sortedSlots)
                  if (slot.id == 'floor')
                    Positioned(
                      left: 0,
                      right: 0,
                      top: (slot.bounds.y + 0.14) * sceneH,
                      bottom: 0,
                      child: ColoredBox(
                        color: widget.floorBaseColor ?? tokens.floorParquetBase,
                      ),
                    ),

              // Visual layers ordered by zIndex -> layer zOffset, isolated with RepaintBoundary.
              for (final SceneSlot slot in sortedSlots)
                ..._buildSlotVisualLayers(
                  slot: slot,
                  sceneW: sceneW,
                  sceneH: sceneH,
                  totalH: totalH,
                  dpr: dpr,
                  tokens: tokens,
                  disableAnimations: disableAnimations,
                  hasCouchSlot: hasCouchSlot,
                ),

              // Interactive normalized touch areas sorted for predictable TalkBack traversal.
              for (int i = 0; i < sortedSlots.length; i++)
                if (sortedSlots[i].id != 'floor' &&
                    _resolveSlotLayers(sortedSlots[i]).isNotEmpty)
                  _buildSlotTouchTarget(
                    slot: sortedSlots[i],
                    sortIndex: i + 1,
                    sceneW: sceneW,
                    sceneH: sceneH,
                  ),

              if (!disableAnimations && _lightSendController.isAnimating)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _lightSendController,
                        builder: (BuildContext context, Widget? child) {
                          return CustomPaint(
                            key: const Key('sending-light-animation-overlay'),
                            painter: _SendingLightPainter(
                              progress: _lightSendController.value,
                              slots: sortedSlots,
                              sceneW: sceneW,
                              sceneH: sceneH,
                              glowColor: tokens.amberGlow,
                              accentColor: tokens.blushPetal,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );

    if (hasOpaqueBackground) {
      canvas = AspectRatio(
        aspectRatio: widget.manifest.numericAspectRatio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: canvas,
        ),
      );
    }

    return canvas;
  }

  List<Widget> _buildSlotVisualLayers({
    required SceneSlot slot,
    required double sceneW,
    required double sceneH,
    required double totalH,
    required double dpr,
    required DeepSkyTokens tokens,
    required bool disableAnimations,
    required bool hasCouchSlot,
  }) {
    final String stateKey = _resolveSlotStateKey(slot);
    final List<SceneLayer> rawLayers = _resolveSlotLayers(slot, stateKey);
    final List<SceneLayer> layers = List<SceneLayer>.from(rawLayers)
      ..sort((SceneLayer a, SceneLayer b) => a.zOffset.compareTo(b.zOffset));

    final bool isContinuousFloor =
        slot.id == 'floor' && widget.expandFloorDownward;
    final double left = isContinuousFloor ? 0 : slot.bounds.x * sceneW;
    final double top = slot.bounds.y * sceneH;
    final double width = isContinuousFloor
        ? sceneW
        : slot.bounds.width * sceneW;
    final double height = isContinuousFloor
        ? math.max(slot.bounds.height * sceneH, totalH - top)
        : slot.bounds.height * sceneH;

    final int decodeW = (width * dpr).round().clamp(32, 1600);
    final int? decodeH = isContinuousFloor
        ? null
        : (height * dpr).round().clamp(32, 1600);

    final List<Widget> widgets = <Widget>[];

    // S4-D02: Flutter-only soft mood aura + smaller randomized drifting emojis for both partners.
    final List<SharedMoodArtifact> activeMoods = widget.activeMoods;
    final bool isMoodAnchor =
        slot.id == 'couch' || (!hasCouchSlot && slot.id == 'couple_on_couch');
    if (activeMoods.isNotEmpty && isMoodAnchor) {
      final double auraSize = math.max(width, height) * 1.15;
      final Color primaryTint = activeMoods.first.ambientTintColor;
      final Color secondaryTint = activeMoods.length >= 2
          ? activeMoods[1].ambientTintColor
          : primaryTint;
      widgets.add(
        Positioned(
          left: left + (width - auraSize) * 0.5,
          top: top - auraSize * 0.14,
          width: auraSize,
          height: auraSize,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: DecoratedBox(
                key: const Key('mood-couch-aura'),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      primaryTint.withValues(
                        alpha: disableAnimations ? 0.22 : 0.28,
                      ),
                      secondaryTint.withValues(
                        alpha: disableAnimations ? 0.09 : 0.14,
                      ),
                      Colors.transparent,
                    ],
                    stops: const <double>[0.0, 0.54, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      if (!disableAnimations && _moodParticles.isNotEmpty) {
        final double centerX = left + width * 0.5;
        final double scale = (sceneW / 400.0).clamp(0.75, 1.3);
        widgets.add(
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  key: const Key('mood-drifting-emojis'),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      for (int i = 0; i < _moodParticles.length; i++)
                        _DriftingMoodEmoji(
                          animation: _moodDriftController,
                          particle: _moodParticles[i],
                          activeMoods: activeMoods,
                          centerX: centerX,
                          couchTop: top,
                          couchHeight: height,
                          sceneW: sceneW,
                          riseDistance: sceneH * 0.34,
                          swayAmplitude: sceneW * 0.028,
                          scale: scale,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    // DD-10 §6.3 hybrid lamp lighting: soft ambient radial amber/rose bloom behind
    // floor_lamp_lit.png directly on the wall-backdrop without extra texture RAM.
    if (slot.id == 'floor_lamp' && stateKey == 'lit') {
      final double glowRadius = math.max(width, height) * 0.9;
      widgets.add(
        Positioned(
          left: left + (width - glowRadius) / 2,
          top: top - glowRadius * 0.12,
          width: glowRadius,
          height: glowRadius,
          child: IgnorePointer(
            child: DecoratedBox(
              key: const Key('floor-lamp-ambient-glow'),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    tokens.amberGlow.withValues(alpha: 0.34),
                    tokens.calmAccent.withValues(alpha: 0.14),
                    Colors.transparent,
                  ],
                  stops: const <double>[0.0, 0.48, 1.0],
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (final SceneLayer layer in layers) {
      final ImageProvider provider = _resolveLayerProvider(
        slot: slot,
        layer: layer,
        cacheWidth: decodeW,
        cacheHeight: decodeH,
      );
      _renderedProviders.add(provider);
      final List<SceneAnimation> anims = slot.animations
          .where((SceneAnimation a) => a.layerId == layer.id)
          .toList(growable: false);

      Widget child = Opacity(
        opacity: layer.opacity.clamp(0.0, 1.0),
        child: Image(
          image: provider,
          fit: isContinuousFloor ? BoxFit.cover : BoxFit.contain,
          alignment: isContinuousFloor ? Alignment.topCenter : Alignment.center,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          filterQuality: FilterQuality.medium,
        ),
      );

      if (anims.isNotEmpty) {
        child = RepaintBoundary(
          child: _Level1LayerAnimator(
            animation: anims.first,
            disableAnimations: disableAnimations,
            child: child,
          ),
        );
      }

      widgets.add(
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: IgnorePointer(child: child),
        ),
      );
    }

    if (slot.id == 'pet_sleeping' && stateKey == 'download') {
      final FittedSizes fitted = applyBoxFit(
        BoxFit.contain,
        const Size(4, 3),
        Size(width, height),
      );
      final double imgW = fitted.destination.width;
      final double imgH = fitted.destination.height;
      final double imgLeft = left + (width - imgW) * 0.5;
      final double imgTop = top + (height - imgH) * 0.5;
      final double spinnerSize = (imgH * 0.13).clamp(10.0, 20.0);
      widgets.add(
        Positioned(
          left: imgLeft + imgW * 0.25 - spinnerSize * 0.5,
          top: imgTop + imgH * 0.34 - spinnerSize * 0.5,
          width: spinnerSize,
          height: spinnerSize,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: CircularProgressIndicator(
                key: const Key('pet-download-forehead-spinner'),
                value: disableAnimations ? 0.75 : null,
                strokeWidth: 2.0,
                color: tokens.calmAccent,
              ),
            ),
          ),
        ),
      );
    }

    return widgets;
  }

  Widget _buildSlotTouchTarget({
    required SceneSlot slot,
    required int sortIndex,
    required double sceneW,
    required double sceneH,
  }) {
    final NormalizedRect area = slot.touchArea;
    return Positioned(
      left: area.x * sceneW,
      top: area.y * sceneH,
      width: area.width * sceneW,
      height: area.height * sceneH,
      child: Semantics(
        sortKey: OrdinalSortKey(sortIndex.toDouble()),
        button: widget.onSlotTapped != null,
        label: slot.accessibilityLabel.resolve(widget.languageCode),
        child: GestureDetector(
          key: Key('scene-slot-${slot.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSlotTapped == null
              ? null
              : () => widget.onSlotTapped!(slot),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _Level1LayerAnimator extends StatefulWidget {
  const _Level1LayerAnimator({
    required this.animation,
    required this.disableAnimations,
    required this.child,
  });

  final SceneAnimation animation;
  final bool disableAnimations;
  final Widget child;

  @override
  State<_Level1LayerAnimator> createState() => _Level1LayerAnimatorState();
}

class _Level1LayerAnimatorState extends State<_Level1LayerAnimator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.animation.durationMs),
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: _resolveCurve(widget.animation.curve),
    );
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant _Level1LayerAnimator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation.durationMs != widget.animation.durationMs) {
      _controller.duration = Duration(
        milliseconds: widget.animation.durationMs,
      );
    }
    if (oldWidget.animation.curve != widget.animation.curve) {
      _curved.dispose();
      _curved = CurvedAnimation(
        parent: _controller,
        curve: _resolveCurve(widget.animation.curve),
      );
    }
    if (oldWidget.disableAnimations != widget.disableAnimations ||
        oldWidget.animation.repeat != widget.animation.repeat) {
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    if (widget.disableAnimations || widget.animation.repeat == 'none') {
      _controller.stop();
      _controller.value = 0.0;
      return;
    }
    if (widget.animation.repeat == 'reverse') {
      _controller.repeat(reverse: true);
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  Curve _resolveCurve(String name) {
    switch (name) {
      case 'easeIn':
        return Curves.easeIn;
      case 'easeOut':
        return Curves.easeOut;
      case 'easeInOut':
        return Curves.easeInOut;
      default:
        return Curves.linear;
    }
  }

  @override
  Widget build(BuildContext context) {
    final SceneAnimation anim = widget.animation;

    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final double v = widget.disableAnimations
            ? anim.from
            : anim.from + (anim.to - anim.from) * _curved.value;
        switch (anim.type) {
          case 'fade':
            return Opacity(opacity: v.clamp(0.0, 1.0), child: child);
          case 'scale':
            return Transform.scale(scale: v, child: child);
          case 'translateY':
            return Transform.translate(offset: Offset(0, v), child: child);
          case 'translateX':
            return Transform.translate(offset: Offset(v, 0), child: child);
          case 'rotate':
            return Transform.rotate(angle: v * math.pi / 180.0, child: child);
          default:
            return child ?? const SizedBox.shrink();
        }
      },
    );
  }
}

/// 3-phase "sending the light" overlay (`S2-D10`):
/// 1. `0.00..0.30`: lamp radial glow expands;
/// 2. `0.30..0.55`: glow condenses into a small luminous orb at the lampshade;
/// 3. `0.55..1.00`: orb flies along a curved arc to the arched window and fades out.
class _SendingLightPainter extends CustomPainter {
  const _SendingLightPainter({
    required this.progress,
    required this.slots,
    required this.sceneW,
    required this.sceneH,
    required this.glowColor,
    required this.accentColor,
  });

  final double progress;
  final List<SceneSlot> slots;
  final double sceneW;
  final double sceneH;
  final Color glowColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    Offset lampOrigin = Offset(sceneW * 0.82, sceneH * 0.39);
    Offset windowTarget = Offset(sceneW * 0.30, sceneH * 0.27);
    for (final SceneSlot slot in slots) {
      if (slot.id == 'floor_lamp') {
        lampOrigin = Offset(
          (slot.bounds.x + slot.bounds.width * 0.5) * sceneW,
          (slot.bounds.y + slot.bounds.height * 0.22) * sceneH,
        );
      } else if (slot.id == 'window') {
        windowTarget = Offset(
          (slot.bounds.x + slot.bounds.width * 0.5) * sceneW,
          (slot.bounds.y + slot.bounds.height * 0.45) * sceneH,
        );
      }
    }

    if (progress < 0.30) {
      final double t = Curves.easeOut.transform(progress / 0.30);
      final double radius = 26.0 + 48.0 * t;
      final Paint auraPaint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            glowColor.withValues(alpha: 0.48 * t),
            accentColor.withValues(alpha: 0.20 * t),
            Colors.transparent,
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: lampOrigin, radius: radius));
      canvas.drawCircle(lampOrigin, radius, auraPaint);
    } else if (progress < 0.55) {
      final double t = Curves.easeInOut.transform((progress - 0.30) / 0.25);
      final double radius = 74.0 * (1.0 - 0.72 * t);
      final Paint condensePaint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withValues(alpha: 0.85 * t),
            glowColor.withValues(alpha: 0.65),
            accentColor.withValues(alpha: 0.15 * (1.0 - t)),
            Colors.transparent,
          ],
          stops: const <double>[0.0, 0.35, 0.7, 1.0],
        ).createShader(Rect.fromCircle(center: lampOrigin, radius: radius));
      canvas.drawCircle(lampOrigin, radius, condensePaint);
    } else {
      final double t = Curves.easeInOutCubic.transform(
        ((progress - 0.55) / 0.45).clamp(0.0, 1.0),
      );
      final Offset control = Offset(
        (lampOrigin.dx + windowTarget.dx) * 0.5,
        math.min(lampOrigin.dy, windowTarget.dy) - sceneH * 0.16,
      );
      final double oneMinusT = 1.0 - t;
      final Offset pos = Offset(
        oneMinusT * oneMinusT * lampOrigin.dx +
            2 * oneMinusT * t * control.dx +
            t * t * windowTarget.dx,
        oneMinusT * oneMinusT * lampOrigin.dy +
            2 * oneMinusT * t * control.dy +
            t * t * windowTarget.dy,
      );
      final double fade = t > 0.75 ? ((1.0 - t) / 0.25).clamp(0.0, 1.0) : 1.0;
      final double orbRadius = 11.0 * (1.0 - 0.3 * t);
      final Paint halo = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            glowColor.withValues(alpha: 0.65 * fade),
            accentColor.withValues(alpha: 0.24 * fade),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: pos, radius: orbRadius * 2.6));
      canvas.drawCircle(pos, orbRadius * 2.6, halo);
      canvas.drawCircle(
        pos,
        orbRadius * 0.6,
        Paint()..color = Colors.white.withValues(alpha: 0.92 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SendingLightPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.sceneW != sceneW ||
        oldDelegate.sceneH != sceneH;
  }
}

class _MoodParticleState {
  _MoodParticleState({
    required this.phaseOffset,
    required this.xOffsetFrac,
    required this.yStartFrac,
    required this.baseFontSize,
    required this.swayPhase,
    required this.swayDir,
    required this.moodIndex,
    required this.lastT,
  });

  final double phaseOffset;
  double xOffsetFrac;
  double yStartFrac;
  double baseFontSize;
  double swayPhase;
  double swayDir;
  int moodIndex;
  double lastT;
}

class _DriftingMoodEmoji extends StatelessWidget {
  const _DriftingMoodEmoji({
    required this.animation,
    required this.particle,
    required this.activeMoods,
    required this.centerX,
    required this.couchTop,
    required this.couchHeight,
    required this.sceneW,
    required this.riseDistance,
    required this.swayAmplitude,
    required this.scale,
  });

  final Animation<double> animation;
  final _MoodParticleState particle;
  final List<SharedMoodArtifact> activeMoods;
  final double centerX;
  final double couchTop;
  final double couchHeight;
  final double sceneW;
  final double riseDistance;
  final double swayAmplitude;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final double t = (animation.value + particle.phaseOffset) % 1.0;
        final double dy = -riseDistance * Curves.easeOut.transform(t);
        final double dx =
            math.sin(t * 2.0 * math.pi + particle.swayPhase) *
            swayAmplitude *
            particle.swayDir;
        final double opacity;
        if (t < 0.18) {
          opacity = (t / 0.18) * 0.42;
        } else if (t < 0.58) {
          opacity = 0.42;
        } else {
          opacity = (1.0 - (t - 0.58) / 0.42).clamp(0.0, 1.0) * 0.42;
        }
        final double fontSize = particle.baseFontSize * scale;
        final double baseX = centerX + particle.xOffsetFrac * sceneW;
        final double originY = couchTop + couchHeight * particle.yStartFrac;
        final String emoji =
            activeMoods[particle.moodIndex.clamp(0, activeMoods.length - 1)]
                .emoji;
        return Positioned(
          left: baseX - fontSize * 0.5,
          top: originY - fontSize * 0.5,
          child: Transform.translate(
            offset: Offset(dx, dy),
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Text(
                emoji,
                style: TextStyle(fontSize: fontSize, height: 1.0),
              ),
            ),
          ),
        );
      },
    );
  }
}
