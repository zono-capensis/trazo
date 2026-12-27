import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show BlendMode, Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/drawing_history.dart';
import 'package:trazo/state/layer_manager.dart';
import 'package:trazo/sync/sync_message.dart';

void main() {
  group('DrawingLayer alphaLock & blendMode serialization', () {
    test('serializes and deserializes alphaLock and every LayerBlendMode', () {
      for (final LayerBlendMode mode in LayerBlendMode.values) {
        final DrawingLayer layer = DrawingLayer(
          id: 'layer-${mode.name}',
          name: 'Capa ${mode.label}',
          isVisible: true,
          isLocked: false,
          alphaLock: true,
          blendMode: mode,
          opacity: 0.75,
          order: 2,
          isTemplateLayer: false,
        );

        final Map<String, dynamic> decoded =
            jsonDecode(jsonEncode(layer.toJson())) as Map<String, dynamic>;
        final DrawingLayer roundTripped = DrawingLayer.fromJson(decoded);

        expect(roundTripped, equals(layer));
        expect(roundTripped.alphaLock, isTrue);
        expect(roundTripped.blendMode, equals(mode));
      }
    });

    test('maps LayerBlendMode values to expected Flutter BlendMode', () {
      expect(LayerBlendMode.normal.flutterBlendMode, equals(BlendMode.srcOver));
      expect(
        LayerBlendMode.multiply.flutterBlendMode,
        equals(BlendMode.multiply),
      );
      expect(LayerBlendMode.screen.flutterBlendMode, equals(BlendMode.screen));
      expect(
        LayerBlendMode.overlay.flutterBlendMode,
        equals(BlendMode.overlay),
      );
      expect(LayerBlendMode.add.flutterBlendMode, equals(BlendMode.plus));
    });

    test('deserializes legacy DrawingLayer JSON without alphaLock/blendMode', () {
      final DrawingLayer legacy = DrawingLayer.fromJson(<String, dynamic>{
        'id': 'legacy-1',
        'name': 'Capa 1',
        'isVisible': true,
        'isLocked': false,
        'opacity': 1.0,
        'order': 0,
        'isTemplateLayer': false,
      });

      expect(legacy.alphaLock, isFalse);
      expect(legacy.blendMode, equals(LayerBlendMode.normal));
    });

    test('LayerManager toggles alphaLock and updates blendMode', () {
      final LayerManager manager = LayerManager();
      final String id = manager.activeLayerId;

      expect(manager.activeLayer.alphaLock, isFalse);
      expect(manager.activeLayer.blendMode, equals(LayerBlendMode.normal));

      manager.toggleAlphaLock(id);
      expect(manager.activeLayer.alphaLock, isTrue);

      manager.setBlendMode(id, LayerBlendMode.multiply);
      expect(manager.activeLayer.blendMode, equals(LayerBlendMode.multiply));

      manager.setAlphaLock(id, false);
      expect(manager.activeLayer.alphaLock, isFalse);
    });
  });

  group('FillOperation, Stroke.clipToAlpha & SyncMessage serialization', () {
    test('FillOperation round-trips cleanly through JSON', () {
      final FillOperation fill = FillOperation(
        id: FillOperation.generateId(),
        layerId: 'layer-bg',
        authorId: 'samsung-s11',
        x: 245.5,
        y: 312.25,
        color: const Color(0xFF16A34A),
        tolerance: 0.24,
        opacity: 0.9,
        timestamp: 1700000123456,
      );

      final Map<String, dynamic> decoded =
          jsonDecode(jsonEncode(fill.toJson())) as Map<String, dynamic>;
      final FillOperation restored = FillOperation.fromJson(decoded);

      expect(restored, equals(fill));
      expect(restored.id, equals(fill.id));
      expect(restored.layerId, equals('layer-bg'));
      expect(restored.authorId, equals('samsung-s11'));
      expect(restored.x, equals(245.5));
      expect(restored.y, equals(312.25));
      expect(restored.color, equals(const Color(0xFF16A34A)));
      expect(restored.tolerance, equals(0.24));
      expect(restored.opacity, equals(0.9));
      expect(restored.timestamp, equals(1700000123456));
    });

    test('Stroke serializes clipToAlpha and defaults false for legacy JSON', () {
      final Stroke alphaClipped = Stroke(
        id: 'stroke-alpha-1',
        layerId: 'layer-1',
        authorId: 'lenovo-tab',
        color: const Color(0xFF9333EA),
        baseWidth: 6.0,
        clipToAlpha: true,
        timestamp: 1000,
        points: const <StrokePoint>[
          StrokePoint(x: 10, y: 20, pressure: 0.5, tilt: 0, timestamp: 1000),
        ],
      );

      final Map<String, dynamic> encoded = alphaClipped.toJson();
      expect(encoded['clipToAlpha'], isTrue);
      expect(Stroke.fromJson(encoded), equals(alphaClipped));

      final Map<String, dynamic> legacyMap = Map<String, dynamic>.from(encoded)
        ..remove('clipToAlpha');
      expect(Stroke.fromJson(legacyMap).clipToAlpha, isFalse);
    });

    test('SyncMessage.fillOperation and fullStateSync serialize fills cleanly', () {
      final FillOperation fill = const FillOperation(
        id: 'fill-sync-1',
        layerId: 'layer-1',
        authorId: 'tablet-a',
        x: 100,
        y: 120,
        color: Color(0xFFDC2626),
        tolerance: 0.18,
        timestamp: 5000,
      );

      final SyncMessage msg = SyncMessage.fillOperation(
        roomCode: 'AB12CD',
        senderId: 'tablet-a',
        fill: fill,
        timestamp: 5001,
      );
      final SyncMessage decodedMsg = SyncMessage.fromJsonString(
        msg.toJsonString(),
      );
      expect(decodedMsg.type, equals(SyncMessageType.fillOperation));
      expect(decodedMsg.fillPayload, equals(fill));

      final SyncMessage fullSync = SyncMessage.fullStateSync(
        roomCode: 'AB12CD',
        senderId: 'tablet-a',
        layers: const <DrawingLayer>[
          DrawingLayer(
            id: DrawingLayer.defaultLayerId,
            name: 'Capa 1',
            order: 0,
          ),
        ],
        strokes: const <Stroke>[],
        fills: <FillOperation>[fill],
        hiddenFillIds: const <String>{'fill-undone'},
        timestamp: 5002,
      );
      final SyncMessage decodedFull = SyncMessage.fromJsonString(
        fullSync.toJsonString(),
      );
      expect(decodedFull.fillsPayload, equals(<FillOperation>[fill]));
      expect(decodedFull.hiddenFillIdsPayload, equals(<String>{'fill-undone'}));
    });

    test('CanvasDocument round-trips fills and stays backward compatible', () {
      final FillOperation fill = const FillOperation(
        id: 'fill-doc-1',
        layerId: 'layer-1',
        authorId: 'local-user',
        x: 50,
        y: 60,
        color: Color(0xFFEA580C),
        tolerance: 0.2,
        timestamp: 4200,
      );

      final CanvasDocument doc = CanvasDocument(
        id: 'doc-1',
        title: 'Ilustración',
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 2),
        layers: const <DrawingLayer>[
          DrawingLayer(
            id: DrawingLayer.defaultLayerId,
            name: 'Capa 1',
            order: 0,
            alphaLock: true,
            blendMode: LayerBlendMode.overlay,
          ),
        ],
        strokes: const <Stroke>[],
        fills: <FillOperation>[fill],
      );

      final Map<String, dynamic> encoded =
          jsonDecode(jsonEncode(doc.toJson())) as Map<String, dynamic>;
      final CanvasDocument restored = CanvasDocument.fromJson(encoded);

      expect(restored.fills, equals(<FillOperation>[fill]));
      expect(restored.layers.first.alphaLock, isTrue);
      expect(restored.layers.first.blendMode, equals(LayerBlendMode.overlay));
      expect(restored.toSummary().strokeCount, equals(0));

      // Legacy document without `fills` key.
      encoded.remove('fills');
      final CanvasDocument legacyRestored = CanvasDocument.fromJson(encoded);
      expect(legacyRestored.fills, isEmpty);
    });
  });

  group('DrawingHistory per-author Undo/Redo with FillOperation', () {
    test('isolates undo/redo of interleaved strokes and fills per authorId', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'alice');

      final Stroke aliceStroke = Stroke(
        id: 's-alice-1',
        layerId: 'layer-1',
        authorId: 'alice',
        color: const Color(0xFF000000),
        baseWidth: 4,
        timestamp: 100,
        points: const <StrokePoint>[
          StrokePoint(x: 10, y: 10, pressure: 0.5, tilt: 0, timestamp: 100),
        ],
      );
      final FillOperation bobFill = const FillOperation(
        id: 'f-bob-1',
        layerId: 'layer-1',
        authorId: 'bob',
        x: 50,
        y: 50,
        color: Color(0xFF2563EB),
        timestamp: 200,
      );
      final FillOperation aliceFill = const FillOperation(
        id: 'f-alice-1',
        layerId: 'layer-1',
        authorId: 'alice',
        x: 80,
        y: 80,
        color: Color(0xFF16A34A),
        timestamp: 300,
      );

      history
        ..recordStroke(aliceStroke)
        ..recordFill(bobFill)
        ..recordFill(aliceFill);

      expect(history.strokes, hasLength(1));
      expect(history.fills, hasLength(2));

      // Alice undoes -> hides aliceFill, Bob's fill remains untouched!
      final HistoryOperationOutcome? undo1 = history.undoOperation(
        authorId: 'alice',
      );
      expect(undo1?.isFill, isTrue);
      expect(undo1?.id, equals('f-alice-1'));
      expect(history.fills.map((FillOperation f) => f.id), equals(<String>['f-bob-1']));

      // Alice undoes again -> hides aliceStroke, Bob's fill still untouched!
      final HistoryOperationOutcome? undo2 = history.undoOperation(
        authorId: 'alice',
      );
      expect(undo2?.isFill, isFalse);
      expect(undo2?.id, equals('s-alice-1'));
      expect(history.strokes, isEmpty);
      expect(history.fills, hasLength(1));

      // Alice redoes -> restores aliceStroke, then aliceFill.
      expect(history.redoOperation(authorId: 'alice')?.id, equals('s-alice-1'));
      expect(history.redoOperation(authorId: 'alice')?.id, equals('f-alice-1'));
      expect(history.strokes, hasLength(1));
      expect(history.fills, hasLength(2));

      // Remote undo for Bob hides only Bob's fill.
      history.applyRemoteUndo(authorId: 'bob', strokeId: 'f-bob-1');
      expect(
        history.fills.map((FillOperation f) => f.id),
        equals(<String>['f-alice-1']),
      );
      history.applyRemoteRedo(authorId: 'bob', strokeId: 'f-bob-1');
      expect(history.fills, hasLength(2));
    });
  });
}
