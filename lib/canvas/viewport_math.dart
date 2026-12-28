import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/widgets.dart' show Matrix4, MatrixUtils;

/// Utility helpers for 2D similarity viewport transforms (pan + uniform scale +
/// free 360° rotation) used by `DrawingCanvas` and viewport HUD badges.
class ViewportMath {
  const ViewportMath._();

  /// Converts a viewport/screen-space [screenPoint] into pure unrotated,
  /// unzoomed canvas (scene) coordinates using the full inverted 4×4 viewport
  /// matrix (undoing translation, scale, and rotation).
  static Offset screenToCanvas(Offset screenPoint, Matrix4 viewportMatrix) {
    final Matrix4? inverse = Matrix4.tryInvert(viewportMatrix);
    if (inverse == null) {
      return screenPoint;
    }
    return MatrixUtils.transformPoint(inverse, screenPoint);
  }

  /// Extracts uniform scale from a 2D similarity [Matrix4] safely even when
  /// rotated.
  static double extractScale(Matrix4 matrix) {
    final double a = matrix.storage[0];
    final double b = matrix.storage[1];
    final double scale = math.sqrt((a * a) + (b * b));
    return scale.isFinite && scale > 0.0 ? scale : 1.0;
  }

  /// Extracts signed rotation angle in radians (`-pi..pi`) from [matrix].
  static double extractRotationRadians(Matrix4 matrix) {
    return math.atan2(matrix.storage[1], matrix.storage[0]);
  }

  /// Extracts signed rotation angle in degrees (`-180..180`) from [matrix].
  static double extractRotationDegrees(Matrix4 matrix) {
    return extractRotationRadians(matrix) * 180.0 / math.pi;
  }

  /// Wraps an angle difference in radians cleanly into `[-pi, +pi]`.
  static double normalizeAngleDelta(double deltaRadians) {
    double d = deltaRadians;
    while (d > math.pi) {
      d -= 2.0 * math.pi;
    }
    while (d < -math.pi) {
      d += 2.0 * math.pi;
    }
    return d;
  }

  /// Composes an incremental pan, focal-anchored zoom, and focal-anchored
  /// rotation onto [currentMatrix] while clamping total scale to
  /// `[minScale, maxScale]`.
  static Matrix4 composeTransform({
    required Matrix4 currentMatrix,
    required Offset previousFocal,
    required Offset currentFocal,
    required double scaleFactor,
    required double rotationDeltaRadians,
    required double minScale,
    required double maxScale,
  }) {
    final double currentScale = extractScale(currentMatrix);
    final double targetScale = (currentScale * scaleFactor).clamp(
      minScale,
      maxScale,
    );
    final double appliedScale = targetScale / currentScale;

    // Compose: T(currentFocal) * R(rotationDelta) * S(appliedScale) * T(-previousFocal) * currentMatrix
    final Matrix4 delta = Matrix4.identity()
      ..translateByDouble(currentFocal.dx, currentFocal.dy, 0.0, 1.0);

    if (rotationDeltaRadians.abs() > 1e-6) {
      delta.rotateZ(rotationDeltaRadians);
    }

    delta
      ..scaleByDouble(appliedScale, appliedScale, 1.0, 1.0)
      ..translateByDouble(-previousFocal.dx, -previousFocal.dy, 0.0, 1.0);

    return delta.multiplied(currentMatrix);
  }
}
