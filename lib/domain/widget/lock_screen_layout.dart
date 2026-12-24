import 'dart:math' as math;

import 'package:deep_sky/domain/widget/widget_projection.dart';

/// Resolved card rectangle and safe-area bounds inside a lock-screen canvas (`ADR-0015`).
class LockScreenCardBounds {
  const LockScreenCardBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.cornerRadius,
    required this.shape,
    required this.safeLeft,
    required this.safeTop,
    required this.safeRight,
    required this.safeBottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
  final double cornerRadius;
  final LockScreenCardShape shape;
  final double safeLeft;
  final double safeTop;
  final double safeRight;
  final double safeBottom;

  double get width => right - left;
  double get height => bottom - top;
  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;
}

/// Pure-Dart 1:1 mirror of Android's `LockScreenLayoutCalculator.kt` (`ADR-0015`).
///
/// Every coordinate is strictly proportional to `(canvasWidth, canvasHeight)` so the
/// Flutter WYSIWYG preview and editor match the rendered `FLAG_LOCK` wallpaper bitmap
/// pixel-for-pixel with zero dead zones.
class LockScreenLayoutCalculator {
  LockScreenLayoutCalculator._();

  static const int minOffsetPercent = 0;
  static const int maxOffsetPercent = 100;
  static const int defaultHorizontalPercent = 50;
  static const int defaultVerticalPercent = 58;

  static const int minScalePercent = 50;
  static const int maxScalePercent = 115;
  static const int defaultScalePercent = 100;

  static const double safeLeftFraction = 0.045;
  static const double safeRightFraction = 0.955;
  static const double safeTopFraction = 0.10;
  static const double safeBottomFraction = 0.90;

  /// Horizontal center-snap tolerance in percentage points while dragging.
  static const int horizontalCenterSnapThreshold = 3;

  static int clampOffsetPercent(int rawPercent) =>
      rawPercent.clamp(minOffsetPercent, maxOffsetPercent);

  static int clampScalePercent(int rawPercent) =>
      rawPercent.clamp(minScalePercent, maxScalePercent);

  static LockScreenCardBounds computeCardBounds({
    required double canvasWidth,
    required double canvasHeight,
    required int verticalOffsetPercent,
    required bool discreet,
    int horizontalOffsetPercent = defaultHorizontalPercent,
    LockScreenCardShape shape = LockScreenCardShape.card,
    int scalePercent = defaultScalePercent,
  }) {
    final double w = math.max(canvasWidth, 1.0);
    final double h = math.max(canvasHeight, 1.0);
    final double scale = clampScalePercent(scalePercent) / 100.0;
    final double xFrac = clampOffsetPercent(horizontalOffsetPercent) / 100.0;
    final double yFrac = clampOffsetPercent(verticalOffsetPercent) / 100.0;

    final double safeLeft = w * safeLeftFraction;
    final double safeRight = w * safeRightFraction;
    final double safeTop = h * safeTopFraction;
    final double safeBottom = h * safeBottomFraction;
    final double maxW = math.max(safeRight - safeLeft, 1.0);
    final double maxH = math.max(safeBottom - safeTop, 1.0);

    late final double cardWidth;
    late final double cardHeight;
    late final double cornerRadius;

    switch (shape) {
      case LockScreenCardShape.card:
        cardWidth = (w * 0.86 * scale).clamp(w * 0.38, maxW);
        final double rawH = discreet ? cardWidth * 0.27 : cardWidth * 0.50;
        cardHeight = rawH.clamp(w * 0.10, math.min(maxH, h * 0.38));
        cornerRadius = cardWidth * 0.068;
      case LockScreenCardShape.cardless:
        cardWidth = (w * 0.86 * scale).clamp(w * 0.38, maxW);
        final double rawH = discreet ? cardWidth * 0.26 : cardWidth * 0.34;
        cardHeight = rawH.clamp(w * 0.10, math.min(maxH, h * 0.28));
        cornerRadius = cardWidth * 0.05;
      case LockScreenCardShape.pill:
        cardWidth = (w * 0.76 * scale).clamp(w * 0.34, maxW);
        cardHeight = (w * 0.165 * scale).clamp(
          w * 0.075,
          math.min(maxH, w * 0.22),
        );
        cornerRadius = cardHeight / 2.0;
      case LockScreenCardShape.square:
        final double maxSide = math.max(
          w * 0.18,
          math.min(maxW * 0.68, maxH * 0.46),
        );
        final double side = (w * 0.44 * scale).clamp(w * 0.18, maxSide);
        cardWidth = side;
        cardHeight = side;
        cornerRadius = side * 0.18;
      case LockScreenCardShape.circle:
        final double maxDiameter = math.max(
          w * 0.16,
          math.min(maxW * 0.56, maxH * 0.38),
        );
        final double diameter = (w * 0.36 * scale).clamp(w * 0.16, maxDiameter);
        cardWidth = diameter;
        cardHeight = diameter;
        cornerRadius = diameter / 2.0;
    }

    final double usableW = math.max(0.0, maxW - cardWidth);
    final double usableH = math.max(0.0, maxH - cardHeight);
    final double left = safeLeft + usableW * xFrac;
    final double top = safeTop + usableH * yFrac;

    return LockScreenCardBounds(
      left: left,
      top: top,
      right: left + cardWidth,
      bottom: top + cardHeight,
      cornerRadius: cornerRadius,
      shape: shape,
      safeLeft: safeLeft,
      safeTop: safeTop,
      safeRight: safeRight,
      safeBottom: safeBottom,
    );
  }

  /// Exact inverse of [computeCardBounds]: converts a dragged `(left, top)` on
  /// `(canvasWidth, canvasHeight)` into clamped `(horizontalPercent, verticalPercent)`.
  static ({int horizontalPercent, int verticalPercent, bool snappedCenterX})
  computeOffsetsFromTopLeft({
    required double canvasWidth,
    required double canvasHeight,
    required double desiredLeft,
    required double desiredTop,
    required bool discreet,
    required LockScreenCardShape shape,
    required int scalePercent,
    bool snapHorizontalCenter = true,
  }) {
    final LockScreenCardBounds ref = computeCardBounds(
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      verticalOffsetPercent: 0,
      horizontalOffsetPercent: 0,
      discreet: discreet,
      shape: shape,
      scalePercent: scalePercent,
    );
    final double usableW = math.max(
      0.0,
      (ref.safeRight - ref.safeLeft) - ref.width,
    );
    final double usableH = math.max(
      0.0,
      (ref.safeBottom - ref.safeTop) - ref.height,
    );

    int xPct;
    if (usableW <= 0.001) {
      xPct = defaultHorizontalPercent;
    } else {
      xPct = (((desiredLeft - ref.safeLeft) / usableW) * 100.0).round().clamp(
        minOffsetPercent,
        maxOffsetPercent,
      );
    }

    int yPct;
    if (usableH <= 0.001) {
      yPct = defaultVerticalPercent;
    } else {
      yPct = (((desiredTop - ref.safeTop) / usableH) * 100.0).round().clamp(
        minOffsetPercent,
        maxOffsetPercent,
      );
    }

    bool snapped = false;
    if (snapHorizontalCenter &&
        (xPct - defaultHorizontalPercent).abs() <=
            horizontalCenterSnapThreshold) {
      xPct = defaultHorizontalPercent;
      snapped = true;
    }

    return (
      horizontalPercent: xPct,
      verticalPercent: yPct,
      snappedCenterX: snapped,
    );
  }

  /// Exact 1:1 mirror of Android's `LockScreenLayoutCalculator.computeDrawingBounds` (`ADR-0016`).
  static LockScreenCardBounds computeDrawingBounds({
    required double canvasWidth,
    required double canvasHeight,
    required int verticalOffsetPercent,
    required bool discreet,
    int horizontalOffsetPercent = defaultHorizontalPercent,
    LockScreenCardShape shape = LockScreenCardShape.card,
    int scalePercent = defaultScalePercent,
  }) {
    final double w = math.max(canvasWidth, 1.0);
    final double h = math.max(canvasHeight, 1.0);
    final double scale = clampScalePercent(scalePercent) / 100.0;
    final double xFrac = clampOffsetPercent(horizontalOffsetPercent) / 100.0;
    final double yFrac = clampOffsetPercent(verticalOffsetPercent) / 100.0;

    final double safeLeft = w * safeLeftFraction;
    final double safeRight = w * safeRightFraction;
    final double safeTop = h * safeTopFraction;
    final double safeBottom = h * safeBottomFraction;
    final double maxW = math.max(safeRight - safeLeft, 1.0);
    final double maxH = math.max(safeBottom - safeTop, 1.0);

    final LockScreenCardShape resolvedShape =
        shape == LockScreenCardShape.cardless
        ? LockScreenCardShape.cardless
        : LockScreenCardShape.card;
    final double cardWidth = (w * 0.78 * scale).clamp(w * 0.34, maxW);
    final double rawHeight = discreet ? cardWidth * 0.30 : cardWidth * 0.76;
    final double cardHeight = rawHeight.clamp(
      w * 0.10,
      math.min(maxH * 0.58, h * 0.42),
    );
    final double cornerRadius = resolvedShape == LockScreenCardShape.cardless
        ? 0.0
        : cardWidth * 0.068;

    final double usableW = math.max(0.0, maxW - cardWidth);
    final double usableH = math.max(0.0, maxH - cardHeight);
    final double left = safeLeft + usableW * xFrac;
    final double top = safeTop + usableH * yFrac;

    return LockScreenCardBounds(
      left: left,
      top: top,
      right: left + cardWidth,
      bottom: top + cardHeight,
      cornerRadius: cornerRadius,
      shape: resolvedShape,
      safeLeft: safeLeft,
      safeTop: safeTop,
      safeRight: safeRight,
      safeBottom: safeBottom,
    );
  }

  /// Exact inverse of [computeDrawingBounds]: converts a dragged `(left, top)` on
  /// `(canvasWidth, canvasHeight)` into clamped `(horizontalPercent, verticalPercent)` (`ADR-0016`).
  static ({int horizontalPercent, int verticalPercent, bool snappedCenterX})
  computeDrawingOffsetsFromTopLeft({
    required double canvasWidth,
    required double canvasHeight,
    required double desiredLeft,
    required double desiredTop,
    required bool discreet,
    required LockScreenCardShape shape,
    required int scalePercent,
    bool snapHorizontalCenter = true,
  }) {
    final LockScreenCardBounds ref = computeDrawingBounds(
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      verticalOffsetPercent: 0,
      horizontalOffsetPercent: 0,
      discreet: discreet,
      shape: shape,
      scalePercent: scalePercent,
    );
    final double usableW = math.max(
      0.0,
      (ref.safeRight - ref.safeLeft) - ref.width,
    );
    final double usableH = math.max(
      0.0,
      (ref.safeBottom - ref.safeTop) - ref.height,
    );

    int xPct;
    if (usableW <= 0.001) {
      xPct = defaultHorizontalPercent;
    } else {
      xPct = (((desiredLeft - ref.safeLeft) / usableW) * 100.0).round().clamp(
        minOffsetPercent,
        maxOffsetPercent,
      );
    }

    int yPct;
    if (usableH <= 0.001) {
      yPct = 76;
    } else {
      yPct = (((desiredTop - ref.safeTop) / usableH) * 100.0).round().clamp(
        minOffsetPercent,
        maxOffsetPercent,
      );
    }

    bool snapped = false;
    if (snapHorizontalCenter &&
        (xPct - defaultHorizontalPercent).abs() <=
            horizontalCenterSnapThreshold) {
      xPct = defaultHorizontalPercent;
      snapped = true;
    }

    return (
      horizontalPercent: xPct,
      verticalPercent: yPct,
      snappedCenterX: snapped,
    );
  }
}
