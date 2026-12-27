import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';

void main() {
  group('CanvasDocument JSON serialization', () {
    test('round-trips full CanvasDocument with layers, strokes, and thumbnailPath', () {
      final DateTime created = DateTime.utc(2026, 12, 27, 10, 0, 0);
      final DateTime updated = DateTime.utc(2026, 12, 27, 10, 15, 30);

      final CanvasDocument original = CanvasDocument(
        id: 'doc-123',
        title: 'Boceto de arquitectura',
        createdAt: created,
        updatedAt: updated,
        layers: const <DrawingLayer>[
          DrawingLayer(
            id: DrawingLayer.vectorTemplateLayerId,
            name: 'Plantilla: Cuadrícula',
            isVisible: true,
            isLocked: true,
            opacity: 0.7,
            order: 0,
            isTemplateLayer: true,
            template: CanvasTemplate.vector(CanvasTemplateType.grid),
          ),
          DrawingLayer(
            id: DrawingLayer.defaultLayerId,
            name: 'Capa 1',
            isVisible: true,
            isLocked: false,
            opacity: 1.0,
            order: 1,
            isTemplateLayer: false,
          ),
        ],
        strokes: <Stroke>[
          Stroke(
            id: 'stroke-1',
            authorId: 'samsung-tab',
            layerId: DrawingLayer.defaultLayerId,
            points: const <StrokePoint>[
              StrokePoint(x: 10, y: 20, pressure: 0.5, tilt: 0.1, timestamp: 10),
              StrokePoint(x: 40, y: 55, pressure: 0.8, tilt: 0.2, timestamp: 20),
            ],
            color: const Color(0xFF1A1A1A),
            baseWidth: 4.0,
            brushType: BrushType.pencil,
            opacity: 0.85,
            timestamp: 10,
          ),
        ],
        thumbnailPath: '/tmp/thumbs/doc-123.png',
      );

      final String rawJson = original.toJsonString();
      final CanvasDocument restored = CanvasDocument.fromJsonString(rawJson);

      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.thumbnailPath, equals('/tmp/thumbs/doc-123.png'));
      expect(restored.layers, hasLength(2));
      expect(restored.strokes, hasLength(1));

      final CanvasDocumentSummary summary = original.toSummary();
      final CanvasDocumentSummary restoredSummary =
          CanvasDocumentSummary.fromJson(
            jsonDecode(jsonEncode(summary.toJson())) as Map<String, dynamic>,
          );
      expect(restoredSummary, equals(summary));
      expect(restoredSummary.strokeCount, equals(1));
    });

    test('createEmpty produces valid unique document without thumbnailPath', () {
      final CanvasDocument doc1 = CanvasDocument.createEmpty(title: 'Prueba');
      final CanvasDocument doc2 = CanvasDocument.createEmpty(title: 'Prueba');

      expect(doc1.id, isNot(equals(doc2.id)));
      expect(doc1.layers, hasLength(1));
      expect(doc1.strokes, isEmpty);
      expect(doc1.thumbnailPath, isNull);
    });
  });
}
