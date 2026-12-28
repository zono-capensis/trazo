import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerEvent;

import '../models/brush_type.dart';

/// Normalizes stylus pressure readings across heterogeneous Android styluses
/// (such as Samsung S Pen EMR and Lenovo Pen AES/WGP/USI) into a consistent
/// `[0.0, 1.0]` range and maps that pressure to smooth brush-aware stroke widths.
class PressureNormalizer {
  /// Creates a [PressureNormalizer] with configurable curve and width bounds.
  const PressureNormalizer({
    this.defaultPressure = 0.5,
    this.responseGamma = 0.85,
    this.smoothingWeight = 0.35,
    this.minWidthFactor = 0.25,
    this.maxWidthFactor = 1.45,
    this.eraserWidthMultiplier = 2.4,
  }) : assert(defaultPressure >= 0.0 && defaultPressure <= 1.0),
       assert(responseGamma > 0.0),
       assert(smoothingWeight >= 0.0 && smoothingWeight < 1.0),
       assert(minWidthFactor > 0.0),
       assert(maxWidthFactor >= minWidthFactor),
       assert(eraserWidthMultiplier > 0.0);

  /// Neutral pressure used when the input device does not provide valid
  /// pressure telemetry (e.g., touch, mouse, or collapsed pressure range).
  final double defaultPressure;

  /// Power-curve exponent applied to linear normalized pressure.
  ///
  /// Values slightly below `1.0` (e.g. `0.85`) boost light-touch responsiveness
  /// on stiffer pens like Lenovo Pen while staying smooth on Samsung S Pen.
  final double responseGamma;

  /// Exponential moving average weight given to the previous pressure sample
  /// (`0.0` disables smoothing; higher values smooth more aggressively).
  final double smoothingWeight;

  /// Width multiplier applied at minimum pressure (`0.0`) for pen strokes.
  final double minWidthFactor;

  /// Width multiplier applied at maximum pressure (`1.0`) for pen strokes.
  final double maxWidthFactor;

  /// Additional width multiplier applied when rendering eraser strokes.
  final double eraserWidthMultiplier;

  /// Returns whether [kind] represents a stylus or inverted stylus eraser.
  static bool isStylusKind(PointerDeviceKind kind) {
    return kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus;
  }

  /// Normalizes pressure directly from a Flutter [PointerEvent].
  double normalizeFromEvent(PointerEvent event, {double? previousPressure}) {
    return normalizeRaw(
      pressure: event.pressure,
      pressureMin: event.pressureMin,
      pressureMax: event.pressureMax,
      kind: event.kind,
      previousPressure: previousPressure,
    );
  }

  /// Normalizes raw pointer pressure parameters into `[0.0, 1.0]`.
  double normalizeRaw({
    required double pressure,
    required double pressureMin,
    required double pressureMax,
    required PointerDeviceKind kind,
    double? previousPressure,
  }) {
    if (!isStylusKind(kind)) {
      return defaultPressure;
    }

    if (!pressure.isFinite || !pressureMin.isFinite || !pressureMax.isFinite) {
      return defaultPressure;
    }

    final double range = pressureMax - pressureMin;
    if (range <= 0.0 || !range.isFinite) {
      return defaultPressure;
    }

    final double linear = ((pressure - pressureMin) / range).clamp(0.0, 1.0);
    final double curved = linear == 0.0
        ? 0.0
        : math.pow(linear, responseGamma).toDouble().clamp(0.0, 1.0);

    if (previousPressure == null || !previousPressure.isFinite) {
      return curved;
    }

    final double blended =
        (previousPressure.clamp(0.0, 1.0) * smoothingWeight) +
        (curved * (1.0 - smoothingWeight));
    return blended.clamp(0.0, 1.0);
  }

  /// Maps a [baseWidth], normalized [pressure] (`[0.0, 1.0]`), optional [tilt],
  /// and [brushType] to the effective rendered stroke width in logical pixels.
  double resolveStrokeWidth({
    required double baseWidth,
    required double pressure,
    BrushType brushType = BrushType.pen,
    double tilt = 0.0,
    bool isEraser = false,
  }) {
    final double clampedPressure = pressure.isFinite
        ? pressure.clamp(0.0, 1.0)
        : defaultPressure;
    final BrushType effectiveBrush = isEraser ? BrushType.eraser : brushType;

    switch (effectiveBrush) {
      case BrushType.pen:
        final double factor =
            minWidthFactor +
            ((maxWidthFactor - minWidthFactor) * clampedPressure);
        return baseWidth * factor;

      case BrushType.pencil:
        // Graphite varies density more than width, with gentle tilt shading.
        final double clampedTilt = tilt.isFinite ? tilt.clamp(0.0, 1.4) : 0.0;
        final double tiltBoost = clampedTilt > 0.35
            ? ((clampedTilt - 0.35) * 0.45)
            : 0.0;
        final double factor = 0.55 + (0.65 * clampedPressure) + tiltBoost;
        return baseWidth * factor;

      case BrushType.marker:
        // Felt/highlighter tips stay broad and consistent across pressures.
        final double factor = 0.90 + (0.25 * clampedPressure);
        return baseWidth * factor;

      case BrushType.airbrush:
        // Airbrush responds smoothly to pressure with a generous soft cone.
        final double factor = 0.75 + (0.85 * clampedPressure);
        return baseWidth * factor;

      case BrushType.eraser:
        final double factor =
            minWidthFactor +
            ((maxWidthFactor - minWidthFactor) * clampedPressure);
        return baseWidth * factor * eraserWidthMultiplier;
    }
  }
}
