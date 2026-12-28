import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show Color, Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';

void main() {
  group('BrushType JSON serialization', () {
    test('round-trips every BrushType enum value', () {
      for (final BrushType brush in BrushType.values) {
        final String encoded = brush.toJson();
        expect(BrushType.fromJson(encoded), equals(brush));
      }
    });

    test('throws FormatException on unknown brush value', () {
      expect(
        () => BrushType.fromJson('watercolor_unknown'),
        throwsFormatException,
      );
    });
  });

  group('StrokePoint JSON serialization', () {
    test('serializes and deserializes with full fidelity', () {
      const StrokePoint original = StrokePoint(
        x: 124.75,
        y: 312.5,
        pressure: 0.68,
        tilt: 0.42,
        timestamp: 1735300000123456,
      );

      final Map<String, dynamic> json = original.toJson();
      final StrokePoint decoded = StrokePoint.fromJson(json);

      expect(decoded, equals(original));
      expect(decoded.hashCode, equals(original.hashCode));
      expect(decoded.offset, equals(const Offset(124.75, 312.5)));
    });

    test('handles JSON string round-trip and integer numeric coercion', () {
      const String rawJson =
          '{"x": 10, "y": 20, "pressure": 1, "tilt": 0, "timestamp": 42}';
      final Map<String, dynamic> decodedMap =
          jsonDecode(rawJson) as Map<String, dynamic>;

      final StrokePoint point = StrokePoint.fromJson(decodedMap);

      expect(point.x, 10.0);
      expect(point.y, 20.0);
      expect(point.pressure, 1.0);
      expect(point.tilt, 0.0);
      expect(point.timestamp, 42);
    });
  });

  group('Stroke JSON serialization', () {
    test('round-trips pen, pencil, marker, and eraser strokes with opacity', () {
      final List<Stroke> cases = <Stroke>[
        Stroke(
          id: 'stroke-pen',
          authorId: 'tablet-samsung-spen',
          points: const <StrokePoint>[
            StrokePoint(
              x: 10.0,
              y: 15.5,
              pressure: 0.25,
              tilt: 0.1,
              timestamp: 1000,
            ),
            StrokePoint(
              x: 24.25,
              y: 38.75,
              pressure: 0.85,
              tilt: 0.35,
              timestamp: 1008,
            ),
          ],
          color: const Color(0xFF1E88E5),
          baseWidth: 4.5,
          brushType: BrushType.pen,
          opacity: 0.95,
          timestamp: 1000,
        ),
        Stroke(
          id: 'stroke-pencil',
          authorId: 'tablet-lenovo-pen',
          points: const <StrokePoint>[
            StrokePoint(
              x: 50.0,
              y: 60.0,
              pressure: 0.45,
              tilt: 0.65,
              timestamp: 2000,
            ),
          ],
          color: const Color(0xFF333333),
          baseWidth: 5.0,
          brushType: BrushType.pencil,
          opacity: 0.80,
          timestamp: 2000,
        ),
        Stroke(
          id: 'stroke-marker',
          authorId: 'tablet-samsung-spen',
          points: const <StrokePoint>[
            StrokePoint(
              x: 100.0,
              y: 120.0,
              pressure: 0.7,
              tilt: 0.0,
              timestamp: 3000,
            ),
          ],
          color: const Color(0xFFF59E0B),
          baseWidth: 18.0,
          brushType: BrushType.marker,
          opacity: 0.45,
          timestamp: 3000,
        ),
        Stroke(
          id: 'stroke-eraser',
          authorId: 'tablet-lenovo-pen',
          points: const <StrokePoint>[],
          color: const Color(0xFF000000),
          baseWidth: 12.0,
          brushType: BrushType.eraser,
          opacity: 1.0,
          timestamp: 4000,
        ),
      ];

      for (final Stroke original in cases) {
        final String encoded = jsonEncode(original.toJson());
        final Map<String, dynamic> map =
            jsonDecode(encoded) as Map<String, dynamic>;
        final Stroke restored = Stroke.fromJson(map);

        expect(restored, equals(original));
        expect(restored.hashCode, equals(original.hashCode));
        expect(restored.brushType, equals(original.brushType));
        expect(restored.opacity, equals(original.opacity));
        expect(restored.isEraser, equals(original.brushType == BrushType.eraser));
      }
    });

    test('deserializes legacy Module 2 JSON without brushType or opacity', () {
      const String legacyInkJson =
          '{"id":"legacy-1","authorId":"u1","points":[],"color":4279900698,'
          '"baseWidth":3.5,"isEraser":false,"timestamp":500}';
      const String legacyEraserJson =
          '{"id":"legacy-2","authorId":"u1","points":[],"color":4278190080,'
          '"baseWidth":6.0,"isEraser":true,"timestamp":600}';

      final Stroke ink = Stroke.fromJson(
        jsonDecode(legacyInkJson) as Map<String, dynamic>,
      );
      final Stroke eraser = Stroke.fromJson(
        jsonDecode(legacyEraserJson) as Map<String, dynamic>,
      );

      expect(ink.brushType, equals(BrushType.pen));
      expect(ink.isEraser, isFalse);
      expect(ink.opacity, equals(1.0));

      expect(eraser.brushType, equals(BrushType.eraser));
      expect(eraser.isEraser, isTrue);
      expect(eraser.opacity, equals(1.0));
    });

    test('enforces unmodifiable points list and generates unique IDs', () {
      final List<StrokePoint> mutableSource = <StrokePoint>[
        const StrokePoint(
          x: 1.0,
          y: 2.0,
          pressure: 0.5,
          tilt: 0.0,
          timestamp: 10,
        ),
      ];

      final Stroke stroke = Stroke(
        id: Stroke.generateId(),
        authorId: 'user-1',
        points: mutableSource,
        color: const Color(0xFF000000),
        baseWidth: 3.0,
        brushType: BrushType.pen,
        timestamp: 10,
      );

      // Mutating the original list does not mutate the stroke.
      mutableSource.clear();
      expect(stroke.points, hasLength(1));

      // Direct mutation of stroke.points throws UnsupportedError.
      expect(
        () => stroke.points.add(
          const StrokePoint(
            x: 3.0,
            y: 4.0,
            pressure: 0.5,
            tilt: 0.0,
            timestamp: 20,
          ),
        ),
        throwsUnsupportedError,
      );

      final Set<String> generatedIds = <String>{
        for (int i = 0; i < 100; i++) Stroke.generateId(),
      };
      expect(generatedIds, hasLength(100));
    });
  });
}
