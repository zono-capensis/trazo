import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show immutable;

import '../models/stroke_point.dart';

/// Geometric shapes recognized by [QuickShapeDetector] when the user pauses
/// and holds the stylus at the end of a stroke.
enum QuickShapeType {
  line,
  circle,
  ellipse,
  rectangle,
  triangle;

  /// Human-readable Spanish label for subtle UI feedback.
  String get label {
    return switch (this) {
      QuickShapeType.line => 'Línea recta',
      QuickShapeType.circle => 'Círculo',
      QuickShapeType.ellipse => 'Óvalo',
      QuickShapeType.rectangle => 'Rectángulo',
      QuickShapeType.triangle => 'Triángulo',
    };
  }
}

/// Output of [QuickShapeDetector.detect] containing the recognized shape kind
/// and clean geometric [StrokePoint]s ready to replace the raw active stroke.
@immutable
class QuickShapeResult {
  /// Creates a [QuickShapeResult].
  const QuickShapeResult({
    required this.type,
    required this.points,
    required this.fitError,
  });

  /// Detected geometric shape category.
  final QuickShapeType type;

  /// Clean geometric points preserving pressure, tilt, and JSON compatibility.
  final List<StrokePoint> points;

  /// Normalized fitting error (lower indicates tighter geometric match).
  final double fitError;
}

/// Pure geometric classifier recognizing hand-drawn straight lines, circles /
/// ellipses, triangles, and rectangles without external ML dependencies.
class QuickShapeDetector {
  const QuickShapeDetector._();

  static const int _minPoints = 5;
  static const double _minStrokeLength = 32.0;

  /// Analyzes [points] and returns a [QuickShapeResult] with clean geometric
  /// replacement points, or `null` if the stroke does not match any supported
  /// shape closely enough.
  static QuickShapeResult? detect(List<StrokePoint> points) {
    if (points.length < _minPoints) {
      return null;
    }

    final List<Offset> offsets = points
        .map<Offset>((StrokePoint p) => p.offset)
        .toList(growable: false);

    final double pathLength = _polylineLength(offsets);
    if (pathLength < _minStrokeLength) {
      return null;
    }

    final _StrokeAverages avg = _computeAverages(points);

    // 1. Check straight line first.
    final QuickShapeResult? lineMatch = _tryDetectLine(
      offsets: offsets,
      pathLength: pathLength,
      avg: avg,
    );
    if (lineMatch != null) {
      return lineMatch;
    }

    // 2. Closed-shape candidates (circle/ellipse, triangle, rectangle).
    final _Bounds bounds = _computeBounds(offsets);
    if (bounds.diagonal < 36.0) {
      return null;
    }

    final double closureRatio =
        (offsets.first - offsets.last).distance / bounds.diagonal;
    if (closureRatio > 0.34) {
      return null;
    }

    final QuickShapeResult? ellipseCandidate = _tryDetectEllipse(
      offsets: offsets,
      bounds: bounds,
      avg: avg,
    );
    final QuickShapeResult? polygonCandidate = _tryDetectPolygon(
      offsets: offsets,
      bounds: bounds,
      avg: avg,
    );

    if (ellipseCandidate == null) {
      return polygonCandidate;
    }
    if (polygonCandidate == null) {
      return ellipseCandidate;
    }
    return polygonCandidate.fitError < ellipseCandidate.fitError
        ? polygonCandidate
        : ellipseCandidate;
  }

  static QuickShapeResult? _tryDetectLine({
    required List<Offset> offsets,
    required double pathLength,
    required _StrokeAverages avg,
  }) {
    final Offset start = offsets.first;
    final Offset end = offsets.last;
    final double chordLength = (end - start).distance;
    if (chordLength < 28.0) {
      return null;
    }

    final double detourRatio = pathLength / chordLength;
    if (detourRatio > 1.16) {
      return null;
    }

    double maxPerpDist = 0.0;
    double sumPerpDist = 0.0;
    for (final Offset pt in offsets) {
      final double d = _distancePointToSegment(pt, start, end);
      if (d > maxPerpDist) {
        maxPerpDist = d;
      }
      sumPerpDist += d;
    }

    final double maxRatio = maxPerpDist / chordLength;
    if (maxRatio > 0.075) {
      return null;
    }

    final List<StrokePoint> linePoints = <StrokePoint>[
      StrokePoint(
        x: start.dx,
        y: start.dy,
        pressure: avg.pressure,
        tilt: avg.tilt,
        timestamp: avg.baseTimestamp,
      ),
      StrokePoint(
        x: end.dx,
        y: end.dy,
        pressure: avg.pressure,
        tilt: avg.tilt,
        timestamp: avg.baseTimestamp + 1,
      ),
    ];

    return QuickShapeResult(
      type: QuickShapeType.line,
      points: linePoints,
      fitError: (sumPerpDist / offsets.length) / chordLength,
    );
  }

  static QuickShapeResult? _tryDetectEllipse({
    required List<Offset> offsets,
    required _Bounds bounds,
    required _StrokeAverages avg,
  }) {
    final double rx = bounds.width * 0.5;
    final double ry = bounds.height * 0.5;
    if (rx < 12.0 || ry < 12.0) {
      return null;
    }

    final Offset center = bounds.center;
    double sumAbsErr = 0.0;
    double maxAbsErr = 0.0;

    // Track angular coverage around center to ensure a full loop (not an arc).
    double sweptAngle = 0.0;
    double? prevAngle;

    for (final Offset pt in offsets) {
      final double nx = (pt.dx - center.dx) / rx;
      final double ny = (pt.dy - center.dy) / ry;
      final double radial = math.sqrt((nx * nx) + (ny * ny));
      final double err = (radial - 1.0).abs();
      sumAbsErr += err;
      if (err > maxAbsErr) {
        maxAbsErr = err;
      }

      final double angle = math.atan2(ny, nx);
      if (prevAngle != null) {
        double delta = angle - prevAngle;
        while (delta > math.pi) {
          delta -= 2.0 * math.pi;
        }
        while (delta < -math.pi) {
          delta += 2.0 * math.pi;
        }
        sweptAngle += delta;
      }
      prevAngle = angle;
    }

    if (sweptAngle.abs() < math.pi * 1.55) {
      return null;
    }

    final double meanErr = sumAbsErr / offsets.length;
    if (meanErr > 0.125 || maxAbsErr > 0.30) {
      return null;
    }

    final double aspect = math.min(rx, ry) / math.max(rx, ry);
    final bool isCircle = aspect >= 0.82;
    final double finalRx = isCircle ? (rx + ry) * 0.5 : rx;
    final double finalRy = isCircle ? (rx + ry) * 0.5 : ry;

    const int segments = 48;
    final List<StrokePoint> ellipsePoints = List<StrokePoint>.generate(
      segments + 1,
      (int i) {
        final double theta = (i * 2.0 * math.pi) / segments;
        return StrokePoint(
          x: center.dx + (math.cos(theta) * finalRx),
          y: center.dy + (math.sin(theta) * finalRy),
          pressure: avg.pressure,
          tilt: avg.tilt,
          timestamp: avg.baseTimestamp + i,
        );
      },
      growable: false,
    );

    return QuickShapeResult(
      type: isCircle ? QuickShapeType.circle : QuickShapeType.ellipse,
      points: ellipsePoints,
      fitError: meanErr,
    );
  }

  static QuickShapeResult? _tryDetectPolygon({
    required List<Offset> offsets,
    required _Bounds bounds,
    required _StrokeAverages avg,
  }) {
    // Simplify open loop with Ramer-Douglas-Peucker.
    final double epsilon = bounds.diagonal * 0.085;
    final List<Offset> simplified = _ramerDouglasPeucker(offsets, epsilon);

    // Build closed vertex ring by removing duplicate closing point & merging
    // vertices that are too close together.
    final List<Offset> vertices = List<Offset>.from(simplified);
    if (vertices.length > 2 &&
        (vertices.first - vertices.last).distance < bounds.diagonal * 0.20) {
      final Offset merged = Offset(
        (vertices.first.dx + vertices.last.dx) * 0.5,
        (vertices.first.dy + vertices.last.dy) * 0.5,
      );
      vertices
        ..removeLast()
        ..[0] = merged;
    }

    // Remove nearly collinear intermediate vertices around the closed ring.
    bool pruned = true;
    while (pruned && vertices.length > 3) {
      pruned = false;
      for (int i = 0; i < vertices.length; i++) {
        final Offset prev =
            vertices[(i - 1 + vertices.length) % vertices.length];
        final Offset curr = vertices[i];
        final Offset next = vertices[(i + 1) % vertices.length];
        final double angleDeg = _interiorAngleDegrees(prev, curr, next);
        if (angleDeg > 152.0 || (curr - prev).distance < bounds.diagonal * 0.14) {
          vertices.removeAt(i);
          pruned = true;
          break;
        }
      }
    }

    if (vertices.length != 3 && vertices.length != 4) {
      return null;
    }

    // Validate minimum edge length.
    for (int i = 0; i < vertices.length; i++) {
      final Offset a = vertices[i];
      final Offset b = vertices[(i + 1) % vertices.length];
      if ((b - a).distance < bounds.diagonal * 0.16) {
        return null;
      }
    }

    // Measure average point-to-polygon-boundary fitting error.
    double sumDist = 0.0;
    for (final Offset pt in offsets) {
      double minDist = double.infinity;
      for (int i = 0; i < vertices.length; i++) {
        final double d = _distancePointToSegment(
          pt,
          vertices[i],
          vertices[(i + 1) % vertices.length],
        );
        if (d < minDist) {
          minDist = d;
        }
      }
      sumDist += minDist;
    }
    final double normalizedErr = (sumDist / offsets.length) / bounds.diagonal;
    if (normalizedErr > 0.085) {
      return null;
    }

    if (vertices.length == 3) {
      final double area = _polygonArea(vertices);
      if (area < bounds.width * bounds.height * 0.15) {
        return null;
      }
      return QuickShapeResult(
        type: QuickShapeType.triangle,
        points: _buildCrispPolygonPoints(vertices, avg),
        fitError: normalizedErr,
      );
    }

    // 4-vertex polygon -> verify rectangle angles (~90° ± 26°).
    for (int i = 0; i < 4; i++) {
      final Offset prev = vertices[(i + 3) % 4];
      final Offset curr = vertices[i];
      final Offset next = vertices[(i + 1) % 4];
      final double angleDeg = _interiorAngleDegrees(prev, curr, next);
      if ((angleDeg - 90.0).abs() > 26.0) {
        return null;
      }
    }

    final List<Offset> cleanRect = _fitCleanRectangle(vertices);
    return QuickShapeResult(
      type: QuickShapeType.rectangle,
      points: _buildCrispPolygonPoints(cleanRect, avg),
      fitError: normalizedErr,
    );
  }

  /// Fits an exact orthogonal rectangle aligned with the user's primary edge
  /// orientation (snapping near-horizontal/vertical edges to 0° cleanly).
  static List<Offset> _fitCleanRectangle(List<Offset> quad) {
    final Offset edge = quad[1] - quad[0];
    double angle = math.atan2(edge.dy, edge.dx);
    // Snap near-axis-aligned rectangles within ±8° to crisp 0°/90°.
    const double snapRad = 8.0 * math.pi / 180.0;
    final double nearestRight = (angle / (math.pi * 0.5)).round() * (math.pi * 0.5);
    if ((angle - nearestRight).abs() <= snapRad) {
      angle = nearestRight;
    }

    final double cosA = math.cos(-angle);
    final double sinA = math.sin(-angle);

    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    for (final Offset pt in quad) {
      final double rx = (pt.dx * cosA) - (pt.dy * sinA);
      final double ry = (pt.dx * sinA) + (pt.dy * cosA);
      if (rx < minX) minX = rx;
      if (rx > maxX) maxX = rx;
      if (ry < minY) minY = ry;
      if (ry > maxY) maxY = ry;
    }

    final double cosBack = math.cos(angle);
    final double sinBack = math.sin(angle);
    Offset toWorld(double x, double y) => Offset(
      (x * cosBack) - (y * sinBack),
      (x * sinBack) + (y * cosBack),
    );

    return <Offset>[
      toWorld(minX, minY),
      toWorld(maxX, minY),
      toWorld(maxX, maxY),
      toWorld(minX, maxY),
    ];
  }

  /// Inserts subtle flanking points near each polygon vertex so midpoint
  /// quadratic Bézier rendering produces crisp geometric corners.
  static List<StrokePoint> _buildCrispPolygonPoints(
    List<Offset> vertices,
    _StrokeAverages avg,
  ) {
    final List<StrokePoint> result = <StrokePoint>[];
    int ts = avg.baseTimestamp;

    void addOffset(Offset o) {
      result.add(
        StrokePoint(
          x: o.dx,
          y: o.dy,
          pressure: avg.pressure,
          tilt: avg.tilt,
          timestamp: ts++,
        ),
      );
    }

    for (int i = 0; i < vertices.length; i++) {
      final Offset a = vertices[i];
      final Offset b = vertices[(i + 1) % vertices.length];
      if (i == 0) {
        addOffset(a);
      }
      addOffset(Offset.lerp(a, b, 0.04)!);
      addOffset(Offset.lerp(a, b, 0.96)!);
      addOffset(b);
    }
    return result;
  }

  static List<Offset> _ramerDouglasPeucker(
    List<Offset> points,
    double epsilon,
  ) {
    if (points.length <= 2) {
      return List<Offset>.from(points);
    }
    double maxDist = 0.0;
    int splitIndex = 0;
    final Offset first = points.first;
    final Offset last = points.last;

    for (int i = 1; i < points.length - 1; i++) {
      final double d = _distancePointToSegment(points[i], first, last);
      if (d > maxDist) {
        maxDist = d;
        splitIndex = i;
      }
    }

    if (maxDist > epsilon) {
      final List<Offset> left = _ramerDouglasPeucker(
        points.sublist(0, splitIndex + 1),
        epsilon,
      );
      final List<Offset> right = _ramerDouglasPeucker(
        points.sublist(splitIndex),
        epsilon,
      );
      return <Offset>[...left.sublist(0, left.length - 1), ...right];
    }

    return <Offset>[first, last];
  }

  static double _distancePointToSegment(Offset p, Offset a, Offset b) {
    final Offset ab = b - a;
    final double lenSq = ab.distanceSquared;
    if (lenSq <= 1e-9) {
      return (p - a).distance;
    }
    final double t = (((p.dx - a.dx) * ab.dx) + ((p.dy - a.dy) * ab.dy)) / lenSq;
    final double clampedT = t.clamp(0.0, 1.0);
    final Offset proj = Offset(a.dx + (ab.dx * clampedT), a.dy + (ab.dy * clampedT));
    return (p - proj).distance;
  }

  static double _interiorAngleDegrees(Offset prev, Offset curr, Offset next) {
    final Offset v1 = prev - curr;
    final Offset v2 = next - curr;
    final double mag = v1.distance * v2.distance;
    if (mag <= 1e-6) {
      return 180.0;
    }
    final double dot = ((v1.dx * v2.dx) + (v1.dy * v2.dy)) / mag;
    return math.acos(dot.clamp(-1.0, 1.0)) * 180.0 / math.pi;
  }

  static double _polygonArea(List<Offset> vertices) {
    double sum = 0.0;
    for (int i = 0; i < vertices.length; i++) {
      final Offset a = vertices[i];
      final Offset b = vertices[(i + 1) % vertices.length];
      sum += (a.dx * b.dy) - (b.dx * a.dy);
    }
    return sum.abs() * 0.5;
  }

  static double _polylineLength(List<Offset> offsets) {
    double total = 0.0;
    for (int i = 1; i < offsets.length; i++) {
      total += (offsets[i] - offsets[i - 1]).distance;
    }
    return total;
  }

  static _Bounds _computeBounds(List<Offset> offsets) {
    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (final Offset o in offsets) {
      if (o.dx < minX) minX = o.dx;
      if (o.dx > maxX) maxX = o.dx;
      if (o.dy < minY) minY = o.dy;
      if (o.dy > maxY) maxY = o.dy;
    }
    return _Bounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY);
  }

  static _StrokeAverages _computeAverages(List<StrokePoint> points) {
    double sumP = 0.0;
    double sumT = 0.0;
    for (final StrokePoint p in points) {
      sumP += p.pressure.isFinite ? p.pressure.clamp(0.0, 1.0) : 0.5;
      sumT += p.tilt.isFinite ? p.tilt : 0.0;
    }
    return _StrokeAverages(
      pressure: sumP / points.length,
      tilt: sumT / points.length,
      baseTimestamp: points.first.timestamp,
    );
  }
}

class _Bounds {
  const _Bounds({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
  });

  final double minX;
  final double maxX;
  final double minY;
  final double maxY;

  double get width => maxX - minX;
  double get height => maxY - minY;
  double get diagonal => math.sqrt((width * width) + (height * height));
  Offset get center => Offset((minX + maxX) * 0.5, (minY + maxY) * 0.5);
}

class _StrokeAverages {
  const _StrokeAverages({
    required this.pressure,
    required this.tilt,
    required this.baseTimestamp,
  });

  final double pressure;
  final double tilt;
  final int baseTimestamp;
}
