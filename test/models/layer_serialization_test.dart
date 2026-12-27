import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';

void main() {
  group('CanvasTemplate JSON serialization', () {
    test('round-trips all CanvasTemplateType values', () {
      for (final CanvasTemplateType type in CanvasTemplateType.values) {
        expect(CanvasTemplateType.fromJson(type.toJson()), equals(type));
      }
    });

    test('throws FormatException on unknown CanvasTemplateType', () {
      expect(
        () => CanvasTemplateType.fromJson('hexagonal'),
        throwsFormatException,
      );
    });

    test('round-trips vector and reference image templates', () {
      const CanvasTemplate vector = CanvasTemplate.vector(
        CanvasTemplateType.isometric,
        spacing: 36.0,
        lineColor: Color(0xFF64748B),
      );
      const CanvasTemplate reference = CanvasTemplate.referenceImage(
        imagePath: '/storage/emulated/0/Pictures/sketch_ref.png',
      );

      final CanvasTemplate restoredVector = CanvasTemplate.fromJson(
        jsonDecode(jsonEncode(vector.toJson())) as Map<String, dynamic>,
      );
      final CanvasTemplate restoredRef = CanvasTemplate.fromJson(
        jsonDecode(jsonEncode(reference.toJson())) as Map<String, dynamic>,
      );

      expect(restoredVector, equals(vector));
      expect(restoredVector.hashCode, equals(vector.hashCode));
      expect(restoredRef, equals(reference));
      expect(restoredRef.isReferenceImage, isTrue);
    });
  });

  group('DrawingLayer JSON serialization', () {
    test('round-trips regular drawing layer with all attributes', () {
      const DrawingLayer original = DrawingLayer(
        id: 'layer-ink',
        name: 'Tinta principal',
        isVisible: false,
        isLocked: true,
        opacity: 0.72,
        order: 2,
        isTemplateLayer: false,
      );

      final DrawingLayer restored = DrawingLayer.fromJson(
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>,
      );

      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.canDraw, isFalse);
    });

    test('round-trips template layer with nested CanvasTemplate', () {
      const DrawingLayer templateLayer = DrawingLayer(
        id: DrawingLayer.vectorTemplateLayerId,
        name: 'Plantilla: Perspectiva',
        isVisible: true,
        isLocked: true,
        opacity: 0.65,
        order: 0,
        isTemplateLayer: true,
        template: CanvasTemplate.vector(CanvasTemplateType.perspective),
      );

      final DrawingLayer restored = DrawingLayer.fromJson(
        jsonDecode(jsonEncode(templateLayer.toJson())) as Map<String, dynamic>,
      );

      expect(restored, equals(templateLayer));
      expect(restored.isTemplateLayer, isTrue);
      expect(restored.template?.type, equals(CanvasTemplateType.perspective));
      expect(restored.canDraw, isFalse);
    });

    test('generates unique UUIDs for layers', () {
      final Set<String> ids = <String>{
        for (int i = 0; i < 64; i++) DrawingLayer.generateId(),
      };
      expect(ids, hasLength(64));
    });
  });

  group('Stroke layerId JSON serialization', () {
    test('round-trips explicit layerId and defaults legacy JSON to defaultLayerId', () {
      final Stroke stroke = Stroke(
        id: 'stroke-layer-2',
        authorId: 'alice',
        layerId: 'layer-sketch',
        points: const <StrokePoint>[
          StrokePoint(x: 12, y: 24, pressure: 0.6, tilt: 0.2, timestamp: 100),
        ],
        color: const Color(0xFF2563EB),
        baseWidth: 4.0,
        brushType: BrushType.pencil,
        opacity: 0.85,
        timestamp: 100,
      );

      final Stroke restored = Stroke.fromJson(
        jsonDecode(jsonEncode(stroke.toJson())) as Map<String, dynamic>,
      );
      expect(restored, equals(stroke));
      expect(restored.layerId, equals('layer-sketch'));

      // Legacy JSON without layerId defaults cleanly.
      const String legacyJson =
          '{"id":"old","authorId":"u1","points":[],"color":4279900698,'
          '"baseWidth":3.5,"brushType":"pen","isEraser":false,"opacity":1.0,"timestamp":10}';
      final Stroke legacy = Stroke.fromJson(
        jsonDecode(legacyJson) as Map<String, dynamic>,
      );
      expect(legacy.layerId, equals(DrawingLayer.defaultLayerId));
    });
  });
}
