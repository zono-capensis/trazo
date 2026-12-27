import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Matrix4, MatrixUtils, Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/viewport_math.dart';

void main() {
  group('ViewportMath', () {
    test('composes pan, scale, and free rotation while keeping focal point locked', () {
      const Offset focal = Offset(300, 250);
      final Matrix4 initial = Matrix4.identity();

      final Matrix4 rotatedAndScaled = ViewportMath.composeTransform(
        currentMatrix: initial,
        previousFocal: focal,
        currentFocal: const Offset(320, 260),
        scaleFactor: 1.5,
        rotationDeltaRadians: math.pi / 4.0, // +45°
        minScale: 0.5,
        maxScale: 5.0,
      );

      expect(ViewportMath.extractScale(rotatedAndScaled), closeTo(1.5, 0.001));
      expect(
        ViewportMath.extractRotationDegrees(rotatedAndScaled),
        closeTo(45.0, 0.05),
      );

      // The scene point originally under `focal` maps exactly to `currentFocal`.
      final Offset mappedFocal = MatrixUtils.transformPoint(
        rotatedAndScaled,
        focal,
      );
      expect(mappedFocal.dx, closeTo(320.0, 0.01));
      expect(mappedFocal.dy, closeTo(260.0, 0.01));
    });
  });
}
