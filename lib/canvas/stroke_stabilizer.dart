import 'dart:ui' show Offset;

/// Real-time exponential moving average (StreamLine / weighted lerp) stabilizer
/// that smooths jitter from high-frequency stylus input (`PointerMoveEvent`)
/// before points are appended to a `Stroke`.
class StrokeStabilizer {
  /// Creates a [StrokeStabilizer] with [stabilization] in `[0.0, 1.0]`.
  ///
  /// - `0.0` disables smoothing (raw input passed through verbatim).
  /// - `1.0` applies strong StreamLine-style smoothing while preserving fluid
  ///   curve tracking.
  StrokeStabilizer({double stabilization = 0.0})
    : _stabilization = stabilization.clamp(0.0, 1.0);

  double _stabilization;
  Offset? _smoothedPosition;

  /// Current stabilization factor in `[0.0, 1.0]`.
  double get stabilization => _stabilization;

  /// Updates the stabilization strength (`0.0..1.0`).
  set stabilization(double value) {
    _stabilization = value.clamp(0.0, 1.0);
  }

  /// Weight applied to each incoming raw sample (`1.0` = raw, lower = smoother).
  double get alpha {
    if (_stabilization <= 0.0) {
      return 1.0;
    }
    return (1.0 - (_stabilization * 0.88)).clamp(0.12, 1.0);
  }

  /// Initializes the filter at the first point of a new stroke.
  Offset start(Offset initialPoint) {
    _smoothedPosition = initialPoint;
    return initialPoint;
  }

  /// Filters an incoming raw pointer sample [rawPoint] in scene coordinates.
  Offset filter(Offset rawPoint) {
    final Offset? previous = _smoothedPosition;
    if (previous == null || _stabilization <= 0.0) {
      _smoothedPosition = rawPoint;
      return rawPoint;
    }
    final Offset next = Offset.lerp(previous, rawPoint, alpha)!;
    _smoothedPosition = next;
    return next;
  }

  /// Clears filter state when a stroke finishes or is cancelled.
  void reset() {
    _smoothedPosition = null;
  }

  /// Pure helper that stabilizes an entire polyline of [points] at the given
  /// [stabilization] level (`0.0..1.0`).
  static List<Offset> stabilizePolyline(
    List<Offset> points,
    double stabilization,
  ) {
    if (points.isEmpty) {
      return const <Offset>[];
    }
    final StrokeStabilizer stabilizer = StrokeStabilizer(
      stabilization: stabilization,
    );
    final List<Offset> result = <Offset>[stabilizer.start(points.first)];
    for (int i = 1; i < points.length; i++) {
      result.add(stabilizer.filter(points[i]));
    }
    return result;
  }
}
