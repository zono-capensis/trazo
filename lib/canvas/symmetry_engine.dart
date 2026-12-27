import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../models/symmetry_mode.dart';

/// Pure geometry helper generating mirrored and radially rotated points and
/// real [Stroke] objects so symmetric drawings render at full speed and sync
/// cleanly across tablets via standard `Stroke` JSON messages.
class SymmetryEngine {
  const SymmetryEngine._();

  /// Returns all symmetric copies of [point] around [center] for [mode].
  ///
  /// Index `0` is always the original [point].
  static List<Offset> mirrorOffset(
    Offset point, {
    required SymmetryMode mode,
    required Offset center,
    int radialAxes = 6,
  }) {
    switch (mode) {
      case SymmetryMode.off:
        return <Offset>[point];

      case SymmetryMode.vertical:
        return <Offset>[
          point,
          Offset((2.0 * center.dx) - point.dx, point.dy),
        ];

      case SymmetryMode.horizontal:
        return <Offset>[
          point,
          Offset(point.dx, (2.0 * center.dy) - point.dy),
        ];

      case SymmetryMode.quadrant:
        final double mx = (2.0 * center.dx) - point.dx;
        final double my = (2.0 * center.dy) - point.dy;
        return <Offset>[
          point,
          Offset(mx, point.dy),
          Offset(point.dx, my),
          Offset(mx, my),
        ];

      case SymmetryMode.radial:
        final int count = radialAxes.clamp(2, 12);
        final double dx = point.dx - center.dx;
        final double dy = point.dy - center.dy;
        return List<Offset>.generate(count, (int i) {
          if (i == 0) {
            return point;
          }
          final double angle = (i * 2.0 * math.pi) / count;
          final double cosA = math.cos(angle);
          final double sinA = math.sin(angle);
          return Offset(
            center.dx + (dx * cosA) - (dy * sinA),
            center.dy + (dx * sinA) + (dy * cosA),
          );
        }, growable: false);
    }
  }

  /// Generates all symmetric point lists corresponding to [points] (excluding
  /// the primary stroke at index 0 when [includePrimary] is `false`).
  static List<List<StrokePoint>> mirrorStrokePoints(
    List<StrokePoint> points, {
    required SymmetryMode mode,
    required Offset center,
    int radialAxes = 6,
    bool includePrimary = true,
  }) {
    if (points.isEmpty || mode == SymmetryMode.off) {
      return includePrimary
          ? <List<StrokePoint>>[List<StrokePoint>.from(points)]
          : const <List<StrokePoint>>[];
    }

    final int branchCount = switch (mode) {
      SymmetryMode.off => 1,
      SymmetryMode.vertical => 2,
      SymmetryMode.horizontal => 2,
      SymmetryMode.quadrant => 4,
      SymmetryMode.radial => radialAxes.clamp(2, 12),
    };

    final List<List<StrokePoint>> branches = List<List<StrokePoint>>.generate(
      branchCount,
      (_) => <StrokePoint>[],
      growable: false,
    );

    for (final StrokePoint pt in points) {
      final List<Offset> mirrored = mirrorOffset(
        pt.offset,
        mode: mode,
        center: center,
        radialAxes: radialAxes,
      );
      for (int i = 0; i < branchCount; i++) {
        final Offset o = mirrored[i];
        branches[i].add(
          pt.copyWith(x: o.dx, y: o.dy),
        );
      }
    }

    return includePrimary ? branches : branches.sublist(1);
  }

  /// Generates real, serializable mirrored [Stroke] copies for [primaryStroke]
  /// (excluding [primaryStroke] itself) with deterministic derived IDs.
  static List<Stroke> generateMirroredStrokes(
    Stroke primaryStroke, {
    required SymmetryMode mode,
    required Offset center,
    int radialAxes = 6,
  }) {
    if (mode == SymmetryMode.off || primaryStroke.points.isEmpty) {
      return const <Stroke>[];
    }

    final List<List<StrokePoint>> mirroredBranches = mirrorStrokePoints(
      primaryStroke.points,
      mode: mode,
      center: center,
      radialAxes: radialAxes,
      includePrimary: false,
    );

    return List<Stroke>.generate(
      mirroredBranches.length,
      (int i) => primaryStroke.copyWith(
        id: '${primaryStroke.id}_sym_${i + 1}',
        points: mirroredBranches[i],
      ),
      growable: false,
    );
  }
}
