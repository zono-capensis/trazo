import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/quick_shape_detector.dart';
import 'package:trazo/models/stroke_point.dart';

StrokePoint _pt(double x, double y, int i) {
  return StrokePoint(x: x, y: y, pressure: 0.6, tilt: 0.1, timestamp: 1000 + i);
}

List<StrokePoint> _samplePolygonPath(List<(double, double)> corners) {
  final List<StrokePoint> pts = <StrokePoint>[];
  int idx = 0;
  for (int c = 0; c < corners.length; c++) {
    final (double x0, double y0) = corners[c];
    final (double x1, double y1) = corners[(c + 1) % corners.length];
    const int stepsPerEdge = 10;
    for (int s = 0; s < stepsPerEdge; s++) {
      final double t = s / stepsPerEdge;
      pts.add(_pt(x0 + ((x1 - x0) * t), y0 + ((y1 - y0) * t), idx++));
    }
  }
  final (double fx, double fy) = corners.first;
  pts.add(_pt(fx, fy, idx));
  return pts;
}

void main() {
  group('QuickShapeDetector', () {
    test('detects a hand-drawn straight line with mild wobble', () {
      final List<StrokePoint> points = List<StrokePoint>.generate(
        20,
        (int i) {
          final double t = i / 19.0;
          final double wobble = math.sin(t * math.pi * 3.0) * 3.0;
          return _pt(50.0 + (t * 240.0), 100.0 + (t * 60.0) + wobble, i);
        },
        growable: false,
      );

      final QuickShapeResult? result = QuickShapeDetector.detect(points);
      expect(result, isNotNull);
      expect(result!.type, equals(QuickShapeType.line));
      expect(result.points, hasLength(2));
      expect(result.points.first.offset, equals(points.first.offset));
      expect(result.points.last.offset, equals(points.last.offset));
    });

    test('detects a hand-drawn circle and generates smooth closed loop', () {
      const double cx = 250.0;
      const double cy = 220.0;
      const double radius = 90.0;

      final List<StrokePoint> points = List<StrokePoint>.generate(
        40,
        (int i) {
          final double theta = (i / 39.0) * math.pi * 2.0;
          final double r = radius + (math.sin(theta * 3.0) * 4.0);
          return _pt(cx + (math.cos(theta) * r), cy + (math.sin(theta) * r), i);
        },
        growable: false,
      );

      final QuickShapeResult? result = QuickShapeDetector.detect(points);
      expect(result, isNotNull);
      expect(result!.type, equals(QuickShapeType.circle));
      expect(result.points.length, greaterThanOrEqualTo(32));
    });

    test('detects a rectangle and a triangle cleanly', () {
      final List<StrokePoint> rectPoints = _samplePolygonPath(<(double, double)>[
        (100, 100),
        (320, 100),
        (320, 240),
        (100, 240),
      ]);
      final QuickShapeResult? rectResult = QuickShapeDetector.detect(rectPoints);
      expect(rectResult, isNotNull);
      expect(rectResult!.type, equals(QuickShapeType.rectangle));

      final List<StrokePoint> triPoints = _samplePolygonPath(<(double, double)>[
        (200, 80),
        (330, 280),
        (70, 280),
      ]);
      final QuickShapeResult? triResult = QuickShapeDetector.detect(triPoints);
      expect(triResult, isNotNull);
      expect(triResult!.type, equals(QuickShapeType.triangle));
    });

    test('returns null for open freehand squiggle strokes', () {
      final List<StrokePoint> sCurve = List<StrokePoint>.generate(
        30,
        (int i) {
          final double t = i / 29.0;
          return _pt(80.0 + (t * 220.0), 200.0 + (math.sin(t * math.pi * 3.0) * 70.0), i);
        },
        growable: false,
      );

      expect(QuickShapeDetector.detect(sCurve), isNull);
    });
  });
}
