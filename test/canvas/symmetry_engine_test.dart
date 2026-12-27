import 'dart:ui' show Color, Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/symmetry_engine.dart';
import 'package:trazo/models/models.dart';

void main() {
  const Offset center = Offset(400, 300);

  Stroke buildPrimaryStroke() {
    return Stroke(
      id: 'stroke-sym-base',
      layerId: 'layer-1',
      authorId: 'tablet-a',
      color: const Color(0xFF2563EB),
      baseWidth: 5.0,
      opacity: 0.85,
      brushType: BrushType.pen,
      clipToAlpha: true,
      timestamp: 1700000000000,
      points: const <StrokePoint>[
        StrokePoint(x: 450, y: 260, pressure: 0.7, tilt: 0.1, timestamp: 10),
        StrokePoint(x: 480, y: 220, pressure: 0.8, tilt: 0.1, timestamp: 20),
      ],
    );
  }

  group('SymmetryEngine', () {
    test('mode off returns only original point and zero mirrored strokes', () {
      final List<Offset> offsets = SymmetryEngine.mirrorOffset(
        const Offset(450, 260),
        mode: SymmetryMode.off,
        center: center,
      );
      expect(offsets, equals(const <Offset>[Offset(450, 260)]));

      final List<Stroke> mirrored = SymmetryEngine.generateMirroredStrokes(
        buildPrimaryStroke(),
        mode: SymmetryMode.off,
        center: center,
      );
      expect(mirrored, isEmpty);
    });

    test('vertical symmetry reflects points across x = center.dx', () {
      final List<Offset> offsets = SymmetryEngine.mirrorOffset(
        const Offset(450, 260),
        mode: SymmetryMode.vertical,
        center: center,
      );

      expect(offsets, hasLength(2));
      expect(offsets[0], equals(const Offset(450, 260)));
      expect(offsets[1].dx, closeTo(350.0, 1e-6));
      expect(offsets[1].dy, closeTo(260.0, 1e-6));

      final List<Stroke> mirrored = SymmetryEngine.generateMirroredStrokes(
        buildPrimaryStroke(),
        mode: SymmetryMode.vertical,
        center: center,
      );
      expect(mirrored, hasLength(1));
      expect(mirrored.first.id, equals('stroke-sym-base_sym_1'));
      expect(mirrored.first.layerId, equals('layer-1'));
      expect(mirrored.first.authorId, equals('tablet-a'));
      expect(mirrored.first.clipToAlpha, isTrue);
      expect(mirrored.first.points[0].x, closeTo(350.0, 1e-6));
      expect(mirrored.first.points[0].y, closeTo(260.0, 1e-6));
      expect(mirrored.first.points[1].x, closeTo(320.0, 1e-6));
      expect(mirrored.first.points[1].y, closeTo(220.0, 1e-6));
    });

    test('horizontal symmetry reflects points across y = center.dy', () {
      final List<Offset> offsets = SymmetryEngine.mirrorOffset(
        const Offset(450, 260),
        mode: SymmetryMode.horizontal,
        center: center,
      );

      expect(offsets, hasLength(2));
      expect(offsets[1].dx, closeTo(450.0, 1e-6));
      expect(offsets[1].dy, closeTo(340.0, 1e-6));

      final List<Stroke> mirrored = SymmetryEngine.generateMirroredStrokes(
        buildPrimaryStroke(),
        mode: SymmetryMode.horizontal,
        center: center,
      );
      expect(mirrored, hasLength(1));
      expect(mirrored.first.points[0].x, closeTo(450.0, 1e-6));
      expect(mirrored.first.points[0].y, closeTo(340.0, 1e-6));
      expect(mirrored.first.points[1].x, closeTo(480.0, 1e-6));
      expect(mirrored.first.points[1].y, closeTo(380.0, 1e-6));
    });

    test('quadrant symmetry generates 3 mirrored strokes (4 quadrants total)', () {
      final List<Stroke> mirrored = SymmetryEngine.generateMirroredStrokes(
        buildPrimaryStroke(),
        mode: SymmetryMode.quadrant,
        center: center,
      );

      expect(mirrored, hasLength(3));
      expect(mirrored[0].id, equals('stroke-sym-base_sym_1'));
      expect(mirrored[1].id, equals('stroke-sym-base_sym_2'));
      expect(mirrored[2].id, equals('stroke-sym-base_sym_3'));

      // (450, 260) around (400, 300) -> (350, 260), (450, 340), (350, 340).
      expect(mirrored[0].points.first.offset, equals(const Offset(350, 260)));
      expect(mirrored[1].points.first.offset, equals(const Offset(450, 340)));
      expect(mirrored[2].points.first.offset, equals(const Offset(350, 340)));
    });

    test('radial symmetry rotates points evenly by 360/axes degrees around center', () {
      // Point directly right of center at distance 100 -> (500, 300).
      final List<Offset> radial4 = SymmetryEngine.mirrorOffset(
        const Offset(500, 300),
        mode: SymmetryMode.radial,
        center: center,
        radialAxes: 4,
      );

      expect(radial4, hasLength(4));
      // 0° -> (500, 300), 90° -> (400, 400), 180° -> (300, 300), 270° -> (400, 200).
      expect(radial4[0].dx, closeTo(500.0, 1e-6));
      expect(radial4[0].dy, closeTo(300.0, 1e-6));
      expect(radial4[1].dx, closeTo(400.0, 1e-6));
      expect(radial4[1].dy, closeTo(400.0, 1e-6));
      expect(radial4[2].dx, closeTo(300.0, 1e-6));
      expect(radial4[2].dy, closeTo(300.0, 1e-6));
      expect(radial4[3].dx, closeTo(400.0, 1e-6));
      expect(radial4[3].dy, closeTo(200.0, 1e-6));

      final List<Stroke> radial6 = SymmetryEngine.generateMirroredStrokes(
        buildPrimaryStroke(),
        mode: SymmetryMode.radial,
        center: center,
        radialAxes: 6,
      );
      expect(radial6, hasLength(5));

      // Distance from center must be preserved for every rotated point.
      final double baseDist =
          (buildPrimaryStroke().points.first.offset - center).distance;
      for (final Stroke s in radial6) {
        expect((s.points.first.offset - center).distance, closeTo(baseDist, 1e-6));
        expect(s.points.first.pressure, equals(0.7));
      }
    });
  });
}
