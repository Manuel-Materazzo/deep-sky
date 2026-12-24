import 'dart:typed_data';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/domain/widget/lock_screen_layout.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:material_ui/material_ui.dart';

/// Editable widget layer on the lock-screen canvas (`ADR-0015`, `ADR-0016`).
enum LockScreenEditableLayer { countdown, drawing }

/// Shared WYSIWYG lock-screen preview and interactive 2D drag canvas (`ADR-0015`, `ADR-0016`).
///
/// Uses [LockScreenLayoutCalculator] — an exact proportional mirror of Android's
/// `LockScreenLayoutCalculator.kt` — inside the device's true portrait aspect ratio so
/// widget shape, size, and 2D position match the rendered `FLAG_LOCK` wallpaper 1:1.
class LockScreenPreviewCanvas extends StatefulWidget {
  const LockScreenPreviewCanvas({
    super.key,
    required this.controller,
    required this.strings,
    required this.tokens,
    required this.horizontalOffsetPercent,
    required this.verticalOffsetPercent,
    required this.cardShape,
    required this.scalePercent,
    required this.backdropMode,
    required this.showFullDetails,
    required this.basePhotoPreview,
    this.countdownEnabled = true,
    this.drawingEnabled = false,
    this.drawingShape = LockScreenCardShape.card,
    this.drawingScalePercent = LockScreenLayoutCalculator.defaultScalePercent,
    this.drawingHorizontalOffsetPercent =
        LockScreenLayoutCalculator.defaultHorizontalPercent,
    this.drawingVerticalOffsetPercent =
        LocalSceneViewState.defaultLockDrawingVerticalOffsetPercent,
    this.activeLayer = LockScreenEditableLayer.countdown,
    this.interactive = false,
    this.onPositionChanged,
    this.onDrawingPositionChanged,
    this.onActiveLayerChanged,
    this.borderRadius = 24,
  });

  final DeepSkyController controller;
  final DeepSkyStrings strings;
  final DeepSkyTokens tokens;
  final int horizontalOffsetPercent;
  final int verticalOffsetPercent;
  final LockScreenCardShape cardShape;
  final int scalePercent;
  final LockScreenBackdropMode backdropMode;
  final bool showFullDetails;
  final Uint8List? basePhotoPreview;
  final bool countdownEnabled;
  final bool drawingEnabled;
  final LockScreenCardShape drawingShape;
  final int drawingScalePercent;
  final int drawingHorizontalOffsetPercent;
  final int drawingVerticalOffsetPercent;
  final LockScreenEditableLayer activeLayer;
  final bool interactive;
  final void Function(int horizontalPercent, int verticalPercent)?
  onPositionChanged;
  final void Function(int horizontalPercent, int verticalPercent)?
  onDrawingPositionChanged;
  final ValueChanged<LockScreenEditableLayer>? onActiveLayerChanged;
  final double borderRadius;

  @override
  State<LockScreenPreviewCanvas> createState() =>
      _LockScreenPreviewCanvasState();
}

class _LockScreenPreviewCanvasState extends State<LockScreenPreviewCanvas> {
  bool _dragging = false;
  bool _snappedCenterX = false;
  double _dragLeft = 0;
  double _dragTop = 0;
  LockScreenEditableLayer _draggingLayer = LockScreenEditableLayer.countdown;

  LockScreenEditableLayer? _resolveTargetLayer({
    required Offset local,
    required LockScreenCardBounds? countdownBounds,
    required LockScreenCardBounds? drawingBounds,
  }) {
    bool hit(LockScreenCardBounds? b) =>
        b != null &&
        local.dx >= b.left &&
        local.dx <= b.right &&
        local.dy >= b.top &&
        local.dy <= b.bottom;

    // Prefer the layer currently on top when both overlap.
    if (widget.activeLayer == LockScreenEditableLayer.drawing) {
      if (hit(drawingBounds)) return LockScreenEditableLayer.drawing;
      if (hit(countdownBounds)) return LockScreenEditableLayer.countdown;
    } else {
      if (hit(countdownBounds)) return LockScreenEditableLayer.countdown;
      if (hit(drawingBounds)) return LockScreenEditableLayer.drawing;
    }

    if (widget.activeLayer == LockScreenEditableLayer.drawing &&
        drawingBounds != null) {
      return LockScreenEditableLayer.drawing;
    }
    if (widget.activeLayer == LockScreenEditableLayer.countdown &&
        countdownBounds != null) {
      return LockScreenEditableLayer.countdown;
    }
    if (countdownBounds != null) return LockScreenEditableLayer.countdown;
    if (drawingBounds != null) return LockScreenEditableLayer.drawing;
    return null;
  }

  void _handlePanStart(
    DragStartDetails details,
    LockScreenCardBounds? countdownBounds,
    LockScreenCardBounds? drawingBounds,
    double canvasW,
    double canvasH,
  ) {
    final Offset local = details.localPosition;
    final LockScreenEditableLayer? target = _resolveTargetLayer(
      local: local,
      countdownBounds: countdownBounds,
      drawingBounds: drawingBounds,
    );
    if (target == null) {
      return;
    }
    _draggingLayer = target;
    if (target != widget.activeLayer) {
      widget.onActiveLayerChanged?.call(target);
    }
    final LockScreenCardBounds bounds =
        target == LockScreenEditableLayer.drawing
        ? drawingBounds!
        : countdownBounds!;

    final bool insideCard =
        local.dx >= bounds.left &&
        local.dx <= bounds.right &&
        local.dy >= bounds.top &&
        local.dy <= bounds.bottom;

    if (insideCard) {
      _dragLeft = bounds.left;
      _dragTop = bounds.top;
    } else {
      _dragLeft = local.dx - bounds.width / 2.0;
      _dragTop = local.dy - bounds.height / 2.0;
      _emitDraggedPosition(canvasW, canvasH);
    }
    final int currentX = target == LockScreenEditableLayer.drawing
        ? widget.drawingHorizontalOffsetPercent
        : widget.horizontalOffsetPercent;
    setState(() {
      _dragging = true;
      _snappedCenterX =
          currentX == LockScreenLayoutCalculator.defaultHorizontalPercent;
    });
  }

  void _handlePanUpdate(
    DragUpdateDetails details,
    double canvasW,
    double canvasH,
  ) {
    if (!_dragging) {
      return;
    }
    _dragLeft += details.delta.dx;
    _dragTop += details.delta.dy;
    _emitDraggedPosition(canvasW, canvasH);
  }

  void _handleTapUp(
    TapUpDetails details,
    LockScreenCardBounds? countdownBounds,
    LockScreenCardBounds? drawingBounds,
    double canvasW,
    double canvasH,
  ) {
    final Offset local = details.localPosition;
    final LockScreenEditableLayer? target = _resolveTargetLayer(
      local: local,
      countdownBounds: countdownBounds,
      drawingBounds: drawingBounds,
    );
    if (target == null) {
      return;
    }
    _draggingLayer = target;
    if (target != widget.activeLayer) {
      widget.onActiveLayerChanged?.call(target);
    }
    final LockScreenCardBounds bounds =
        target == LockScreenEditableLayer.drawing
        ? drawingBounds!
        : countdownBounds!;
    _dragLeft = local.dx - bounds.width / 2.0;
    _dragTop = local.dy - bounds.height / 2.0;
    _emitDraggedPosition(canvasW, canvasH);
  }

  void _emitDraggedPosition(double canvasW, double canvasH) {
    if (_draggingLayer == LockScreenEditableLayer.drawing) {
      final result =
          LockScreenLayoutCalculator.computeDrawingOffsetsFromTopLeft(
            canvasWidth: canvasW,
            canvasHeight: canvasH,
            desiredLeft: _dragLeft,
            desiredTop: _dragTop,
            discreet: !widget.showFullDetails,
            shape: widget.drawingShape,
            scalePercent: widget.drawingScalePercent,
            snapHorizontalCenter: true,
          );
      if (_snappedCenterX != result.snappedCenterX) {
        setState(() => _snappedCenterX = result.snappedCenterX);
      }
      widget.onDrawingPositionChanged?.call(
        result.horizontalPercent,
        result.verticalPercent,
      );
      return;
    }

    final result = LockScreenLayoutCalculator.computeOffsetsFromTopLeft(
      canvasWidth: canvasW,
      canvasHeight: canvasH,
      desiredLeft: _dragLeft,
      desiredTop: _dragTop,
      discreet: !widget.showFullDetails,
      shape: widget.cardShape,
      scalePercent: widget.scalePercent,
      snapHorizontalCenter: true,
    );
    if (_snappedCenterX != result.snappedCenterX) {
      setState(() => _snappedCenterX = result.snappedCenterX);
    }
    widget.onPositionChanged?.call(
      result.horizontalPercent,
      result.verticalPercent,
    );
  }

  void _handlePanEnd() {
    if (_dragging || _snappedCenterX) {
      setState(() {
        _dragging = false;
        _snappedCenterX = false;
      });
    }
  }

  List<Color> _skyColors(BuildContext context) {
    final bool isLight = Theme.of(context).brightness == Brightness.light;
    switch (widget.controller.sceneState.skyPeriod) {
      case SkyPeriod.day:
        return isLight
            ? const <Color>[
                Color(0xFFFAF2EC),
                Color(0xFFF3DDE7),
                Color(0xFFE8D6E6),
              ]
            : const <Color>[
                Color(0xFF2D3652),
                Color(0xFF272B47),
                Color(0xFF1D1B32),
              ];
      case SkyPeriod.twilight:
        return isLight
            ? const <Color>[
                Color(0xFFF3DDE7),
                Color(0xFFE7C9D8),
                Color(0xFFD8C1D9),
              ]
            : const <Color>[
                Color(0xFF311F3E),
                Color(0xFF2B1A38),
                Color(0xFF1A1025),
              ];
      case SkyPeriod.night:
        return isLight
            ? const <Color>[
                Color(0xFFE5DFEE),
                Color(0xFFD6CEE3),
                Color(0xFFCBBFDF),
              ]
            : const <Color>[
                Color(0xFF13091E),
                Color(0xFF190F24),
                Color(0xFF120B1D),
              ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final double aspectRatio =
        widget.controller.widgetCapabilities.canvasAspectRatio;
    final SharedCountdown? active = widget.controller.sceneState.homeCountdown;
    final bool celebratory =
        widget.controller.sceneState.homeCountdownCelebratory;
    final bool compactTime =
        widget.cardShape == LockScreenCardShape.circle ||
        widget.cardShape == LockScreenCardShape.square;
    final String remainingText = active == null
        ? ''
        : (celebratory
              ? widget.strings.countdownCelebratoryBadge
              : widget.strings.formatCountdownRemaining(
                  active.targetAtUtc.difference(widget.controller.nowUtc),
                  compact: compactTime,
                ));
    final Uint8List? coverBytes =
        (widget.showFullDetails && active?.coverBlob != null)
        ? widget.controller.peekCountdownCoverBytes(active!.coverBlob)
        : null;
    final SharedDrawing? activeDrawing =
        widget.controller.sceneState.latestActiveDrawing;
    final Uint8List? drawingPreviewBytes =
        (widget.showFullDetails && activeDrawing != null)
        ? widget.controller.peekActiveDrawingPreviewBytes()
        : null;

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: widget.tokens.cardBorder.withValues(alpha: 0.7),
            width: 1.5,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius - 1.5),
          child: MediaQuery.withNoTextScaling(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double canvasW = constraints.maxWidth;
                final double canvasH = constraints.maxHeight;
                final LockScreenCardBounds? countdownBounds =
                    widget.countdownEnabled
                    ? LockScreenLayoutCalculator.computeCardBounds(
                        canvasWidth: canvasW,
                        canvasHeight: canvasH,
                        verticalOffsetPercent: widget.verticalOffsetPercent,
                        horizontalOffsetPercent: widget.horizontalOffsetPercent,
                        discreet: !widget.showFullDetails,
                        shape: widget.cardShape,
                        scalePercent: widget.scalePercent,
                      )
                    : null;
                final LockScreenCardBounds? drawingBounds =
                    widget.drawingEnabled
                    ? LockScreenLayoutCalculator.computeDrawingBounds(
                        canvasWidth: canvasW,
                        canvasHeight: canvasH,
                        verticalOffsetPercent:
                            widget.drawingVerticalOffsetPercent,
                        horizontalOffsetPercent:
                            widget.drawingHorizontalOffsetPercent,
                        discreet: !widget.showFullDetails,
                        shape: widget.drawingShape,
                        scalePercent: widget.drawingScalePercent,
                      )
                    : null;
                final LockScreenCardBounds? guideBounds =
                    (_draggingLayer == LockScreenEditableLayer.drawing
                        ? drawingBounds
                        : countdownBounds) ??
                    countdownBounds ??
                    drawingBounds;
                final bool bothVisible =
                    countdownBounds != null && drawingBounds != null;

                final int dragX =
                    _draggingLayer == LockScreenEditableLayer.drawing
                    ? widget.drawingHorizontalOffsetPercent
                    : widget.horizontalOffsetPercent;
                final int dragY =
                    _draggingLayer == LockScreenEditableLayer.drawing
                    ? widget.drawingVerticalOffsetPercent
                    : widget.verticalOffsetPercent;

                Widget? buildCountdownLayer() {
                  if (countdownBounds == null) {
                    return null;
                  }
                  final bool isSelected =
                      widget.interactive &&
                      bothVisible &&
                      widget.activeLayer == LockScreenEditableLayer.countdown;
                  final bool isDraggingThis =
                      widget.interactive &&
                      _dragging &&
                      _draggingLayer == LockScreenEditableLayer.countdown;
                  return Positioned(
                    left: countdownBounds.left,
                    top: countdownBounds.top,
                    width: countdownBounds.width,
                    height: countdownBounds.height,
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          countdownBounds.cornerRadius,
                        ),
                        border: isDraggingThis
                            ? Border.all(
                                color: Colors.white.withValues(alpha: 0.9),
                                width: 1.5,
                              )
                            : (isSelected
                                  ? Border.all(
                                      color: widget.tokens.calmAccent
                                          .withValues(alpha: 0.7),
                                      width: 1.2,
                                    )
                                  : null),
                      ),
                      child: _LockScreenCardVisual(
                        bounds: countdownBounds,
                        strings: widget.strings,
                        active: active,
                        remainingText: remainingText,
                        discreet: !widget.showFullDetails,
                        celebratory: celebratory,
                        coverBytes: coverBytes,
                        partnerInitial:
                            WidgetProjectionMapper.extractPartnerInitial(
                              widget.controller.partnerDisplayLabel,
                            ),
                      ),
                    ),
                  );
                }

                Widget? buildDrawingLayer() {
                  if (drawingBounds == null) {
                    return null;
                  }
                  final bool isSelected =
                      widget.interactive &&
                      bothVisible &&
                      widget.activeLayer == LockScreenEditableLayer.drawing;
                  final bool isDraggingThis =
                      widget.interactive &&
                      _dragging &&
                      _draggingLayer == LockScreenEditableLayer.drawing;
                  return Positioned(
                    left: drawingBounds.left,
                    top: drawingBounds.top,
                    width: drawingBounds.width,
                    height: drawingBounds.height,
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          drawingBounds.cornerRadius,
                        ),
                        border: isDraggingThis
                            ? Border.all(
                                color: Colors.white.withValues(alpha: 0.9),
                                width: 1.5,
                              )
                            : (isSelected
                                  ? Border.all(
                                      color: widget.tokens.calmAccent
                                          .withValues(alpha: 0.7),
                                      width: 1.2,
                                    )
                                  : null),
                      ),
                      child: _LockScreenDrawingVisual(
                        bounds: drawingBounds,
                        strings: widget.strings,
                        drawing: activeDrawing,
                        previewBytes: drawingPreviewBytes,
                        discreet: !widget.showFullDetails,
                      ),
                    ),
                  );
                }

                final Widget? countdownLayer = buildCountdownLayer();
                final Widget? drawingLayer = buildDrawingLayer();

                final Widget content = Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _buildBackdrop(context, canvasW, canvasH),
                    _buildLockChrome(canvasW, canvasH),
                    if (widget.interactive && _dragging && guideBounds != null)
                      _buildSafeGuides(guideBounds, canvasW, canvasH),
                    if (widget.activeLayer ==
                        LockScreenEditableLayer.drawing) ...<Widget>[
                      ?countdownLayer,
                      ?drawingLayer,
                    ] else ...<Widget>[?drawingLayer, ?countdownLayer],
                    if (widget.interactive && _dragging)
                      Positioned(
                        top: canvasH * 0.032,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xCC13091E),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Text(
                              'X $dragX% · Y $dragY%',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );

                if (!widget.interactive) {
                  return content;
                }
                return GestureDetector(
                  key: const Key('lock-editor-drag-surface'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (DragStartDetails d) => _handlePanStart(
                    d,
                    countdownBounds,
                    drawingBounds,
                    canvasW,
                    canvasH,
                  ),
                  onPanUpdate: (DragUpdateDetails d) =>
                      _handlePanUpdate(d, canvasW, canvasH),
                  onPanEnd: (_) => _handlePanEnd(),
                  onPanCancel: _handlePanEnd,
                  onTapUp: (TapUpDetails d) => _handleTapUp(
                    d,
                    countdownBounds,
                    drawingBounds,
                    canvasW,
                    canvasH,
                  ),
                  child: content,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBackdrop(BuildContext context, double canvasW, double canvasH) {
    if (widget.backdropMode == LockScreenBackdropMode.photo &&
        widget.basePhotoPreview != null) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.memory(
            widget.basePhotoPreview!,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0x5513091E),
                  Color(0x26190F24),
                  Color(0x7313091E),
                ],
                stops: <double>[0.0, 0.5, 1.0],
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _skyColors(context),
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.56, -0.60),
              radius: 0.72,
              colors: <Color>[Color(0x26F472B6), Colors.transparent],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.60, -0.24),
              radius: 0.60,
              colors: <Color>[Color(0x1AFBBF24), Colors.transparent],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLockChrome(double canvasW, double canvasH) {
    final double clockSize = (canvasW * 0.165).clamp(16.0, 44.0);
    final double iconSize = (canvasW * 0.06).clamp(9.0, 18.0);
    final double shortcutSize = (canvasW * 0.085).clamp(11.0, 24.0);
    final bool isLightSky =
        widget.backdropMode == LockScreenBackdropMode.sky &&
        Theme.of(context).brightness == Brightness.light;
    final Color chromeInk = isLightSky
        ? const Color(0xCC3D0026)
        : Colors.white.withValues(alpha: 0.88);
    final Color chromeMuted = isLightSky
        ? const Color(0x883D0026)
        : Colors.white.withValues(alpha: 0.45);

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned(
            top: canvasH * 0.095,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.lock_outline_rounded,
                  size: iconSize,
                  color: chromeInk,
                ),
                SizedBox(height: canvasH * 0.008),
                Text(
                  '21:42',
                  style: TextStyle(
                    color: chromeInk,
                    fontSize: clockSize,
                    fontWeight: FontWeight.w500,
                    height: 1.0,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: canvasW * 0.09,
            bottom: canvasH * 0.04,
            child: Container(
              width: shortcutSize,
              height: shortcutSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: chromeMuted.withValues(alpha: 0.22),
              ),
            ),
          ),
          Positioned(
            right: canvasW * 0.09,
            bottom: canvasH * 0.04,
            child: Container(
              width: shortcutSize,
              height: shortcutSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: chromeMuted.withValues(alpha: 0.22),
              ),
            ),
          ),
          Positioned(
            bottom: canvasH * 0.016,
            left: canvasW * 0.34,
            right: canvasW * 0.34,
            child: Container(
              height: (canvasH * 0.005).clamp(2.0, 4.0),
              decoration: BoxDecoration(
                color: chromeMuted,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSafeGuides(
    LockScreenCardBounds bounds,
    double canvasW,
    double canvasH,
  ) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned(
            left: bounds.safeLeft,
            top: bounds.safeTop,
            width: bounds.safeRight - bounds.safeLeft,
            height: bounds.safeBottom - bounds.safeTop,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.22),
                  width: 1,
                ),
              ),
            ),
          ),
          if (_snappedCenterX)
            Positioned(
              left: canvasW / 2.0 - 0.5,
              top: bounds.safeTop,
              width: 1,
              height: bounds.safeBottom - bounds.safeTop,
              child: ColoredBox(
                color: widget.tokens.calmAccent.withValues(alpha: 0.72),
              ),
            ),
        ],
      ),
    );
  }
}

class _LockScreenCardVisual extends StatelessWidget {
  const _LockScreenCardVisual({
    required this.bounds,
    required this.strings,
    required this.active,
    required this.remainingText,
    required this.discreet,
    required this.celebratory,
    required this.coverBytes,
    this.partnerInitial,
  });

  final LockScreenCardBounds bounds;
  final DeepSkyStrings strings;
  final SharedCountdown? active;
  final String remainingText;
  final bool discreet;
  final bool celebratory;
  final Uint8List? coverBytes;
  final String? partnerInitial;

  @override
  Widget build(BuildContext context) {
    final double radius = bounds.cornerRadius;
    if (active == null) {
      if (bounds.shape == LockScreenCardShape.cardless) {
        return Center(
          child: Padding(
            padding: EdgeInsets.all((bounds.width * 0.05).clamp(4.0, 12.0)),
            child: Text(
              strings.widgetEmptyPreviewTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFFFF1F2),
                fontSize: (bounds.width * 0.065).clamp(7.0, 14.0),
                fontWeight: FontWeight.w600,
                shadows: const <Shadow>[
                  Shadow(
                    color: Color(0xB313091E),
                    offset: Offset(0, 1),
                    blurRadius: 4,
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xC2251B31),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
        ),
        alignment: Alignment.center,
        padding: EdgeInsets.all((bounds.width * 0.08).clamp(4.0, 14.0)),
        child: Text(
          strings.widgetEmptyPreviewTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: const Color(0xFFFFF1F2),
            fontSize: (bounds.width * 0.075).clamp(7.0, 14.0),
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    switch (bounds.shape) {
      case LockScreenCardShape.card:
        return _buildWideCard(radius);
      case LockScreenCardShape.cardless:
        return _buildCardless();
      case LockScreenCardShape.pill:
        return _buildPill(radius);
      case LockScreenCardShape.square:
        return _buildSquare(radius);
      case LockScreenCardShape.circle:
        return _buildCircle(radius);
    }
  }

  Widget _buildCardless() {
    final double unit = bounds.width / 360.0;
    final String selfLabel = strings.widgetCardlessSelfLabel;
    final String partnerLabel = discreet ? '♥' : (partnerInitial ?? '♥');
    final bool warmCelebratory = celebratory && !discreet;
    final String headerText = discreet
        ? '${strings.widgetDiscreetPreviewTitle}: $remainingText'
        : (celebratory
              ? remainingText
              : '${strings.widgetCardlessNextReunionPrefix}: $remainingText');
    final String loc = active!.location?.trim() ?? '';
    final String caption = <String>[
      '${active!.emoji} ${active!.title}'.trim(),
      if (loc.isNotEmpty) loc,
    ].join(' • ');
    final double avatarSize = (discreet ? 44.0 : 52.0) * unit;
    const List<Shadow> textShadows = <Shadow>[
      Shadow(color: Color(0xB313091E), offset: Offset(0, 1), blurRadius: 4),
    ];

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 4.0 * unit,
        vertical: 2.0 * unit,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            headerText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: warmCelebratory
                  ? const Color(0xFFFDE68A)
                  : const Color(0xFFFFF1F2),
              fontSize: (13.0 * unit).clamp(6.0, 17.0),
              fontWeight: FontWeight.w700,
              height: 1.1,
              shadows: textShadows,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.0 * unit),
            child: Row(
              children: <Widget>[
                Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: warmCelebratory
                        ? const Color(0x33FBBF24)
                        : const Color(0x24FFF1F2),
                    border: Border.all(
                      color: warmCelebratory
                          ? const Color(0x99FDE68A)
                          : const Color(0x73FBCFE8),
                      width: (1.2 * unit).clamp(0.7, 2.0),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    selfLabel,
                    maxLines: 1,
                    style: TextStyle(
                      color: const Color(0xFFFFF1F2),
                      fontSize: (15.5 * unit).clamp(6.5, 20.0),
                      fontWeight: FontWeight.w700,
                      shadows: textShadows,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.0 * unit),
                    child: CustomPaint(
                      size: Size(double.infinity, avatarSize * 0.5),
                      painter: _CardlessBridgePainter(
                        lineColor: warmCelebratory
                            ? const Color(0x80FDE68A)
                            : const Color(0x73FBCFE8),
                        unit: unit,
                      ),
                      child: Center(
                        child: Text(
                          '♥',
                          style: TextStyle(
                            color: warmCelebratory
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFFF472B6),
                            fontSize: (19.0 * unit).clamp(8.0, 24.0),
                            height: 1.0,
                            shadows: const <Shadow>[
                              Shadow(color: Color(0x8CF472B6), blurRadius: 10),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: warmCelebratory
                        ? const Color(0x33FBBF24)
                        : const Color(0x2EFFAFD3),
                    border: Border.all(
                      color: warmCelebratory
                          ? const Color(0x99FDE68A)
                          : const Color(0x80FFAFD3),
                      width: (1.2 * unit).clamp(0.7, 2.0),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    partnerLabel,
                    maxLines: 1,
                    style: TextStyle(
                      color: warmCelebratory
                          ? const Color(0xFFFDE68A)
                          : const Color(0xFFFDA4AF),
                      fontSize: (15.5 * unit).clamp(6.5, 20.0),
                      fontWeight: FontWeight.w700,
                      shadows: textShadows,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!discreet)
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: warmCelebratory
                    ? const Color(0xFFFDE68A)
                    : const Color(0xFFDAC0C9),
                fontSize: (11.0 * unit).clamp(5.0, 14.0),
                height: 1.1,
                shadows: textShadows,
              ),
            )
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _buildBackgroundSurface(double radius, {bool darkVeil = false}) {
    if (discreet) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xC2251B31),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (coverBytes != null)
            Image.memory(
              coverBytes!,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            )
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    Color(0xFF2B1B3E),
                    Color(0xFF54244E),
                    Color(0xFF1F1330),
                  ],
                ),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0x5513091E),
                  Color(0x26190F24),
                  Color(0xE6190F24),
                ],
                stops: <double>[0.0, 0.4, 1.0],
              ),
            ),
          ),
          if (darkVeil) const ColoredBox(color: Color(0x78190F24)),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: celebratory
                    ? const Color(0xCCFBBF24)
                    : const Color(0x4DFFAFD3),
                width: celebratory ? 1.5 : 1.0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWideCard(double radius) {
    final double unit = bounds.width / 360.0;
    if (discreet) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _buildBackgroundSurface(radius),
          _buildHorizontalRow(
            unit: unit,
            title: '✨ ${strings.widgetDiscreetPreviewTitle}',
            subtitle: strings.widgetDiscreetPreviewSubtitle,
            isDiscreetStyle: true,
          ),
        ],
      );
    }

    final double barMargin = 12.0 * unit;
    final double barH = 54.0 * unit;
    final String loc = active!.location?.trim() ?? '';

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _buildBackgroundSurface(radius),
        Positioned(
          left: barMargin,
          right: barMargin,
          bottom: barMargin,
          height: barH,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 10.0 * unit),
            decoration: BoxDecoration(
              color: const Color(0xE6190F24),
              borderRadius: BorderRadius.circular(16.0 * unit),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${active!.emoji} ${active!.title}'.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFFFFF1F2),
                          fontSize: (13.5 * unit).clamp(6.0, 18.0),
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                      if (loc.isNotEmpty)
                        Text(
                          loc,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: celebratory
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFDAC0C9),
                            fontSize: (11.0 * unit).clamp(5.0, 14.0),
                            height: 1.15,
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: 6.0 * unit),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 8.0 * unit,
                    vertical: 4.0 * unit,
                  ),
                  decoration: BoxDecoration(
                    color: celebratory
                        ? const Color(0x40FBBF24)
                        : const Color(0x26FFAFD3),
                    borderRadius: BorderRadius.circular(12.0 * unit),
                  ),
                  child: Text(
                    remainingText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFFFFF1F2),
                      fontSize: (11.5 * unit).clamp(5.5, 16.0),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPill(double radius) {
    final double unit = bounds.width / 320.0;
    final String title = discreet
        ? '✨ ${strings.widgetDiscreetPreviewTitle}'
        : '${active!.emoji} ${active!.title}'.trim();
    final String subtitle = discreet
        ? strings.widgetDiscreetPreviewSubtitle
        : (active!.location?.trim() ?? '');

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _buildBackgroundSurface(radius, darkVeil: !discreet),
        _buildHorizontalRow(
          unit: unit,
          title: title,
          subtitle: subtitle,
          isDiscreetStyle: discreet,
        ),
      ],
    );
  }

  Widget _buildHorizontalRow({
    required double unit,
    required String title,
    required String subtitle,
    required bool isDiscreetStyle,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.0 * unit),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFFFFF1F2),
                    fontSize: (14.0 * unit).clamp(6.0, 18.0),
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: celebratory && !isDiscreetStyle
                          ? const Color(0xFFFDE68A)
                          : const Color(0xFFDAC0C9),
                      fontSize: (11.0 * unit).clamp(5.0, 14.0),
                      height: 1.15,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 8.0 * unit),
          Flexible(
            flex: 0,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: 9.0 * unit,
                vertical: 5.0 * unit,
              ),
              decoration: BoxDecoration(
                color: celebratory && !isDiscreetStyle
                    ? const Color(0x40FBBF24)
                    : const Color(0xB3190F24),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: celebratory && !isDiscreetStyle
                      ? const Color(0xCCFBBF24)
                      : const Color(0x33FFAFD3),
                ),
              ),
              child: Text(
                remainingText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFFFFF1F2),
                  fontSize: (12.5 * unit).clamp(5.5, 16.0),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSquare(double radius) {
    final double unit = bounds.width / 180.0;
    final double pad = 13.0 * unit;

    if (discreet) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _buildBackgroundSurface(radius),
          Padding(
            padding: EdgeInsets.all(pad),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  '✨',
                  style: TextStyle(fontSize: (22.0 * unit).clamp(9.0, 26.0)),
                ),
                Text(
                  strings.widgetDiscreetPreviewTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFDAC0C9),
                    fontSize: (11.5 * unit).clamp(5.5, 14.0),
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.0 * unit,
                    vertical: 4.5 * unit,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xB3190F24),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0x38FFAFD3)),
                  ),
                  child: Text(
                    remainingText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFFFFF1F2),
                      fontSize: (13.5 * unit).clamp(6.0, 17.0),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _buildBackgroundSurface(radius),
        Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Container(
                width: (34.0 * unit).clamp(14.0, 38.0),
                height: (34.0 * unit).clamp(14.0, 38.0),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: celebratory
                      ? const Color(0xCC6D295B)
                      : const Color(0xCC190F24),
                ),
                alignment: Alignment.center,
                child: Text(
                  active!.emoji,
                  style: TextStyle(fontSize: (16.0 * unit).clamp(7.5, 20.0)),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    active!.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFFFFF1F2),
                      fontSize: (13.5 * unit).clamp(6.0, 16.0),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 5.0 * unit),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8.0 * unit,
                      vertical: 3.5 * unit,
                    ),
                    decoration: BoxDecoration(
                      color: celebratory
                          ? const Color(0x4DFBBF24)
                          : const Color(0xCC190F24),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      remainingText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: celebratory
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFFFFF1F2),
                        fontSize: (12.5 * unit).clamp(5.5, 15.0),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCircle(double radius) {
    final double unit = bounds.width / 150.0;
    final String icon = discreet ? '✨' : active!.emoji;
    final String caption = discreet ? 'Deep Sky' : active!.title;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _buildBackgroundSurface(radius, darkVeil: !discreet),
        Padding(
          padding: EdgeInsets.all(14.0 * unit),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                icon,
                style: TextStyle(
                  fontSize: (22.0 * unit).clamp(8.5, 24.0),
                  height: 1.0,
                ),
              ),
              SizedBox(height: 5.0 * unit),
              Text(
                remainingText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: celebratory && !discreet
                      ? const Color(0xFFFDE68A)
                      : const Color(0xFFFFF1F2),
                  fontSize: (15.0 * unit).clamp(6.5, 18.0),
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
              if (caption.isNotEmpty) ...<Widget>[
                SizedBox(height: 3.0 * unit),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFDAC0C9),
                    fontSize: (10.0 * unit).clamp(5.0, 12.0),
                    height: 1.1,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CardlessBridgePainter extends CustomPainter {
  const _CardlessBridgePainter({required this.lineColor, required this.unit});

  final Color lineColor;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = lineColor
      ..strokeWidth = (1.6 * unit).clamp(0.9, 2.5)
      ..strokeCap = StrokeCap.round;
    final double y = size.height / 2.0;
    final double midX = size.width / 2.0;
    final double gapHalf = (16.0 * unit).clamp(8.0, 22.0);
    final double dash = (5.5 * unit).clamp(2.5, 8.0);
    final double space = (4.5 * unit).clamp(2.0, 6.5);

    double x = 0.0;
    while (x + dash < midX - gapHalf) {
      canvas.drawLine(Offset(x, y), Offset(x + dash, y), paint);
      x += dash + space;
    }
    x = midX + gapHalf;
    while (x + dash <= size.width) {
      canvas.drawLine(Offset(x, y), Offset(x + dash, y), paint);
      x += dash + space;
    }
  }

  @override
  bool shouldRepaint(_CardlessBridgePainter oldDelegate) =>
      oldDelegate.lineColor != lineColor || oldDelegate.unit != unit;
}

class _LockScreenDrawingVisual extends StatelessWidget {
  const _LockScreenDrawingVisual({
    required this.bounds,
    required this.strings,
    required this.drawing,
    required this.previewBytes,
    required this.discreet,
  });

  final LockScreenCardBounds bounds;
  final DeepSkyStrings strings;
  final SharedDrawing? drawing;
  final Uint8List? previewBytes;
  final bool discreet;

  @override
  Widget build(BuildContext context) {
    final bool isCardless = bounds.shape == LockScreenCardShape.cardless;
    final double radius = bounds.cornerRadius;
    final double pad = (bounds.width * 0.05).clamp(2.0, 10.0);
    const List<Shadow> cardlessShadows = <Shadow>[
      Shadow(color: Color(0xAA000000), offset: Offset(0, 1), blurRadius: 4),
    ];

    Widget inner;
    if (discreet) {
      final String title = drawing?.isMyTurn == true
          ? '🎨 ${strings.lockEditorDrawingDiscreetTurn}'
          : '🎨 ${strings.lockEditorDrawingDiscreetTitle}';
      final bool showSubtitle = bounds.height >= 26.0;
      inner = Center(
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFFFF1F2),
                    fontSize: (bounds.width * 0.068).clamp(6.0, 14.0),
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    shadows: isCardless ? cardlessShadows : null,
                  ),
                ),
                if (showSubtitle) ...<Widget>[
                  SizedBox(height: (bounds.height * 0.04).clamp(1.0, 4.0)),
                  Text(
                    strings.widgetDiscreetPreviewSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: const Color(0xFFDAC0C9),
                      fontSize: (bounds.width * 0.052).clamp(5.0, 11.0),
                      height: 1.1,
                      shadows: isCardless ? cardlessShadows : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    } else if (drawing == null || drawing!.turns.isEmpty) {
      inner = Center(
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.brush_rounded,
                  size: (bounds.width * 0.14).clamp(10.0, 24.0),
                  color: const Color(0xFFFFAFD3),
                ),
                SizedBox(height: (bounds.height * 0.04).clamp(2.0, 6.0)),
                Text(
                  strings.lockEditorDrawingEmptyPreview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFFFF1F2),
                    fontSize: (bounds.width * 0.062).clamp(6.0, 13.0),
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                    shadows: isCardless ? cardlessShadows : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      final String badgeText = drawing!.isMyTurn
          ? strings.drawingYourTurnBadge
          : strings.lockEditorDrawingLayer;
      final String note = drawing!.latestTurn?.note?.trim() ?? '';
      inner = Padding(
        padding: EdgeInsets.all(pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              badgeText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: const Color(0xFFFFF1F2),
                fontSize: (bounds.width * 0.062).clamp(5.5, 13.0),
                fontWeight: FontWeight.w700,
                shadows: isCardless ? cardlessShadows : null,
              ),
            ),
            Expanded(
              child: Center(
                child: previewBytes != null
                    ? Image.memory(
                        previewBytes!,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                      )
                    : Icon(
                        Icons.gesture_rounded,
                        size: (bounds.width * 0.24).clamp(14.0, 36.0),
                        color: const Color(0xCCFFAFD3),
                      ),
              ),
            ),
            if (note.isNotEmpty)
              Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFFDAC0C9),
                  fontSize: (bounds.width * 0.052).clamp(5.0, 11.0),
                  shadows: isCardless ? cardlessShadows : null,
                ),
              ),
          ],
        ),
      );
    }

    if (isCardless) {
      return inner;
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xE613091E),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0x4DFFAFD3)),
      ),
      child: inner,
    );
  }
}
