import 'package:deep_sky/domain/widget/lock_screen_layout.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'computeCardBounds stays within safe bounds for every shape and size',
    () {
      const List<(double, double)> sizes = <(double, double)>[
        (1080, 2400),
        (1440, 3200),
        (720, 1280),
        (200, 444),
      ];
      for (final (double w, double h) in sizes) {
        for (final LockScreenCardShape shape in LockScreenCardShape.values) {
          for (final bool discreet in <bool>[true, false]) {
            for (final int scale in <int>[50, 75, 100, 115]) {
              for (final int xPct in <int>[0, 50, 100]) {
                for (final int yPct in <int>[0, 58, 100]) {
                  final LockScreenCardBounds bounds =
                      LockScreenLayoutCalculator.computeCardBounds(
                        canvasWidth: w,
                        canvasHeight: h,
                        verticalOffsetPercent: yPct,
                        horizontalOffsetPercent: xPct,
                        discreet: discreet,
                        shape: shape,
                        scalePercent: scale,
                      );
                  expect(
                    bounds.left,
                    greaterThanOrEqualTo(bounds.safeLeft - 0.01),
                  );
                  expect(
                    bounds.right,
                    lessThanOrEqualTo(bounds.safeRight + 0.01),
                  );
                  expect(
                    bounds.top,
                    greaterThanOrEqualTo(bounds.safeTop - 0.01),
                  );
                  expect(
                    bounds.bottom,
                    lessThanOrEqualTo(bounds.safeBottom + 0.01),
                  );
                  expect(bounds.width, greaterThan(0));
                  expect(bounds.height, greaterThan(0));
                  if (shape == LockScreenCardShape.square ||
                      shape == LockScreenCardShape.circle) {
                    expect(bounds.width, closeTo(bounds.height, 0.01));
                  }
                  if (shape == LockScreenCardShape.circle ||
                      shape == LockScreenCardShape.pill) {
                    expect(
                      bounds.cornerRadius,
                      closeTo(bounds.height / 2, 0.01),
                    );
                  }
                }
              }
            }
          }
        }
      }
    },
  );

  test('computeCardBounds is strictly scale-invariant between Flutter preview and Android bitmap', () {
    for (final LockScreenCardShape shape in LockScreenCardShape.values) {
      for (final bool discreet in <bool>[true, false]) {
        final LockScreenCardBounds nativeBounds =
            LockScreenLayoutCalculator.computeCardBounds(
              canvasWidth: 1080,
              canvasHeight: 2400,
              verticalOffsetPercent: 64,
              horizontalOffsetPercent: 25,
              discreet: discreet,
              shape: shape,
              scalePercent: 92,
            );
        final LockScreenCardBounds previewBounds =
            LockScreenLayoutCalculator.computeCardBounds(
              canvasWidth: 270,
              canvasHeight: 600,
              verticalOffsetPercent: 64,
              horizontalOffsetPercent: 25,
              discreet: discreet,
              shape: shape,
              scalePercent: 92,
            );
        expect(
          previewBounds.left / 270,
          closeTo(nativeBounds.left / 1080, 1e-6),
        );
        expect(previewBounds.top / 600, closeTo(nativeBounds.top / 2400, 1e-6));
        expect(
          previewBounds.width / 270,
          closeTo(nativeBounds.width / 1080, 1e-6),
        );
        expect(
          previewBounds.height / 600,
          closeTo(nativeBounds.height / 2400, 1e-6),
        );
        expect(
          previewBounds.cornerRadius / 270,
          closeTo(nativeBounds.cornerRadius / 1080, 1e-6),
        );
      }
    }
  });

  test('computeOffsetsFromTopLeft round-trips 2D drag coordinates and snaps center X', () {
    final LockScreenCardBounds target =
        LockScreenLayoutCalculator.computeCardBounds(
          canvasWidth: 300,
          canvasHeight: 660,
          verticalOffsetPercent: 72,
          horizontalOffsetPercent: 18,
          discreet: false,
          shape: LockScreenCardShape.square,
          scalePercent: 100,
        );
    final res = LockScreenLayoutCalculator.computeOffsetsFromTopLeft(
      canvasWidth: 300,
      canvasHeight: 660,
      desiredLeft: target.left,
      desiredTop: target.top,
      discreet: false,
      shape: LockScreenCardShape.square,
      scalePercent: 100,
      snapHorizontalCenter: true,
    );
    expect(res.horizontalPercent, 18);
    expect(res.verticalPercent, 72);
    expect(res.snappedCenterX, isFalse);

    // Near horizontal center (52%) snaps cleanly to 50%.
    final LockScreenCardBounds nearCenter =
        LockScreenLayoutCalculator.computeCardBounds(
          canvasWidth: 300,
          canvasHeight: 660,
          verticalOffsetPercent: 40,
          horizontalOffsetPercent: 52,
          discreet: true,
          shape: LockScreenCardShape.circle,
          scalePercent: 100,
        );
    final snapped = LockScreenLayoutCalculator.computeOffsetsFromTopLeft(
      canvasWidth: 300,
      canvasHeight: 660,
      desiredLeft: nearCenter.left,
      desiredTop: nearCenter.top,
      discreet: true,
      shape: LockScreenCardShape.circle,
      scalePercent: 100,
      snapHorizontalCenter: true,
    );
    expect(snapped.horizontalPercent, 50);
    expect(snapped.verticalPercent, 40);
    expect(snapped.snappedCenterX, isTrue);
  });

  test('cardless shape parses cleanly and is slimmer than wide card', () {
    expect(
      LockScreenCardShape.fromStorage('cardless'),
      LockScreenCardShape.cardless,
    );
    final LockScreenCardBounds wideCard =
        LockScreenLayoutCalculator.computeCardBounds(
          canvasWidth: 1080,
          canvasHeight: 2400,
          verticalOffsetPercent: 58,
          discreet: false,
          shape: LockScreenCardShape.card,
        );
    final LockScreenCardBounds cardless =
        LockScreenLayoutCalculator.computeCardBounds(
          canvasWidth: 1080,
          canvasHeight: 2400,
          verticalOffsetPercent: 58,
          discreet: false,
          shape: LockScreenCardShape.cardless,
        );
    expect(cardless.width, closeTo(wideCard.width, 0.01));
    expect(cardless.height, lessThan(wideCard.height));
  });

  test('computeDrawingOffsetsFromTopLeft round-trips 2D drawing drag coordinates and snaps center X', () {
    final LockScreenCardBounds target =
        LockScreenLayoutCalculator.computeDrawingBounds(
          canvasWidth: 300,
          canvasHeight: 660,
          verticalOffsetPercent: 80,
          horizontalOffsetPercent: 22,
          discreet: false,
          shape: LockScreenCardShape.cardless,
          scalePercent: 90,
        );
    final res = LockScreenLayoutCalculator.computeDrawingOffsetsFromTopLeft(
      canvasWidth: 300,
      canvasHeight: 660,
      desiredLeft: target.left,
      desiredTop: target.top,
      discreet: false,
      shape: LockScreenCardShape.cardless,
      scalePercent: 90,
      snapHorizontalCenter: true,
    );
    expect(res.horizontalPercent, 22);
    expect(res.verticalPercent, 80);
    expect(res.snappedCenterX, isFalse);

    final LockScreenCardBounds nearCenter =
        LockScreenLayoutCalculator.computeDrawingBounds(
          canvasWidth: 300,
          canvasHeight: 660,
          verticalOffsetPercent: 70,
          horizontalOffsetPercent: 48,
          discreet: true,
          shape: LockScreenCardShape.card,
          scalePercent: 100,
        );
    final snapped = LockScreenLayoutCalculator.computeDrawingOffsetsFromTopLeft(
      canvasWidth: 300,
      canvasHeight: 660,
      desiredLeft: nearCenter.left,
      desiredTop: nearCenter.top,
      discreet: true,
      shape: LockScreenCardShape.card,
      scalePercent: 100,
      snapHorizontalCenter: true,
    );
    expect(snapped.horizontalPercent, 50);
    expect(snapped.verticalPercent, 70);
    expect(snapped.snappedCenterX, isTrue);
  });

  test('scale 50% produces strictly smaller bounds than 75% for all shapes and drawing', () {
    for (final LockScreenCardShape shape in LockScreenCardShape.values) {
      final LockScreenCardBounds small =
          LockScreenLayoutCalculator.computeCardBounds(
            canvasWidth: 1080,
            canvasHeight: 2400,
            verticalOffsetPercent: 58,
            discreet: false,
            shape: shape,
            scalePercent: 50,
          );
      final LockScreenCardBounds previousMin =
          LockScreenLayoutCalculator.computeCardBounds(
            canvasWidth: 1080,
            canvasHeight: 2400,
            verticalOffsetPercent: 58,
            discreet: false,
            shape: shape,
            scalePercent: 75,
          );
      expect(small.width, lessThan(previousMin.width));
      expect(small.height, lessThan(previousMin.height));
    }

    final LockScreenCardBounds smallDrawing =
        LockScreenLayoutCalculator.computeDrawingBounds(
          canvasWidth: 1080,
          canvasHeight: 2400,
          verticalOffsetPercent: 76,
          discreet: false,
          shape: LockScreenCardShape.card,
          scalePercent: 50,
        );
    final LockScreenCardBounds previousMinDrawing =
        LockScreenLayoutCalculator.computeDrawingBounds(
          canvasWidth: 1080,
          canvasHeight: 2400,
          verticalOffsetPercent: 76,
          discreet: false,
          shape: LockScreenCardShape.card,
          scalePercent: 75,
        );
    expect(smallDrawing.width, lessThan(previousMinDrawing.width));
    expect(smallDrawing.height, lessThan(previousMinDrawing.height));
  });
}
