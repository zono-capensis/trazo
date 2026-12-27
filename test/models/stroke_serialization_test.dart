import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show Color, Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';

void main() {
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
    test('round-trips ink stroke through jsonEncode and jsonDecode', () {
      final Stroke original = Stroke(
        id: 'stroke-001',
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
        isEraser: false,
        timestamp: 1000,
      );

      final String encoded = jsonEncode(original.toJson());
      final Map<String, dynamic> map =
          jsonDecode(encoded) as Map<String, dynamic>;
      final Stroke restored = Stroke.fromJson(map);

      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.id, equals('stroke-001'));
      expect(restored.authorId, equals('tablet-samsung-spen'));
      expect(restored.color, equals(const Color(0xFF1E88E5)));
      expect(restored.baseWidth, equals(4.5));
      expect(restored.isEraser, isFalse);
      expect(restored.timestamp, equals(1000));
      expect(restored.points, hasLength(2));
    });

    test('round-trips eraser stroke and empty points list', () {
      final Stroke eraser = Stroke(
        id: 'eraser-99',
        authorId: 'tablet-lenovo-pen',
        points: const <StrokePoint>[],
        color: const Color(0xFF000000),
        baseWidth: 6.0,
        isEraser: true,
        timestamp: 2000,
      );

      final Stroke restored = Stroke.fromJson(
        jsonDecode(jsonEncode(eraser.toJson())) as Map<String, dynamic>,
      );

      expect(restored, equals(eraser));
      expect(restored.isEraser, isTrue);
      expect(restored.points, isEmpty);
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
        isEraser: false,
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
