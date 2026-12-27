import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/sync/sync.dart';

void main() {
  group('RoomCodeGenerator', () {
    test('generates valid 6-character uppercase codes and normalizes input', () {
      for (int i = 0; i < 30; i++) {
        final String code = RoomCodeGenerator.generate();
        expect(code.length, equals(6));
        expect(RoomCodeGenerator.isValid(code), isTrue);
      }

      expect(RoomCodeGenerator.normalize(' ab-12 cd '), equals('AB12CD'));
      expect(RoomCodeGenerator.isValid('ab12cd'), isTrue);
      expect(RoomCodeGenerator.isValid('ABC'), isFalse);
      expect(RoomCodeGenerator.isValid('AB12C!'), isFalse);
    });
  });

  group('SyncMessage JSON serialization', () {
    final Stroke sampleStroke = Stroke(
      id: 'stroke-42',
      authorId: 'samsung-tab',
      layerId: 'layer-ink',
      points: const <StrokePoint>[
        StrokePoint(x: 10, y: 20, pressure: 0.4, tilt: 0.1, timestamp: 100),
        StrokePoint(x: 30, y: 40, pressure: 0.8, tilt: 0.2, timestamp: 110),
      ],
      color: const Color(0xFF2563EB),
      baseWidth: 4.0,
      brushType: BrushType.pen,
      opacity: 0.9,
      timestamp: 100,
    );

    const DrawingLayer sampleLayer = DrawingLayer(
      id: 'layer-ink',
      name: 'Tinta',
      isVisible: true,
      isLocked: false,
      opacity: 0.85,
      order: 1,
      isTemplateLayer: false,
    );

    test('round-trips stroke_start, stroke_points_delta, and stroke_end', () {
      final SyncMessage start = SyncMessage.strokeStart(
        roomCode: 'K7M9PQ',
        senderId: 'samsung-tab',
        stroke: sampleStroke,
        timestamp: 1000,
      );
      final SyncMessage decodedStart = SyncMessage.fromJsonString(
        start.toJsonString(),
      );
      expect(decodedStart.type, equals(SyncMessageType.strokeStart));
      expect(decodedStart.type.wireValue, equals('stroke_start'));
      expect(decodedStart.roomCode, equals('K7M9PQ'));
      expect(decodedStart.strokePayload, equals(sampleStroke));

      final SyncMessage delta = SyncMessage.strokePointsDelta(
        roomCode: 'K7M9PQ',
        senderId: 'samsung-tab',
        strokeId: sampleStroke.id,
        points: const <StrokePoint>[
          StrokePoint(x: 50, y: 60, pressure: 0.7, tilt: 0.15, timestamp: 120),
          StrokePoint(x: 70, y: 80, pressure: 0.6, tilt: 0.12, timestamp: 130),
        ],
        timestamp: 1024,
      );
      final SyncMessage decodedDelta = SyncMessage.fromJsonString(
        delta.toJsonString(),
      );
      expect(decodedDelta.type, equals(SyncMessageType.strokePointsDelta));
      expect(decodedDelta.type.wireValue, equals('stroke_points_delta'));
      expect(decodedDelta.strokeIdPayload, equals('stroke-42'));
      expect(decodedDelta.deltaPointsPayload, hasLength(2));

      final SyncMessage end = SyncMessage.strokeEnd(
        roomCode: 'K7M9PQ',
        senderId: 'samsung-tab',
        strokeId: sampleStroke.id,
        finalStroke: sampleStroke,
        timestamp: 1050,
      );
      final SyncMessage decodedEnd = SyncMessage.fromJsonString(
        end.toJsonString(),
      );
      expect(decodedEnd.type, equals(SyncMessageType.strokeEnd));
      expect(decodedEnd.type.wireValue, equals('stroke_end'));
      expect(decodedEnd.strokeIdPayload, equals('stroke-42'));
      expect(decodedEnd.isCancelledPayload, isFalse);
      expect(decodedEnd.strokePayload, equals(sampleStroke));
    });

    test('round-trips layer_update, undo, redo, cursor_presence, and full_state_sync', () {
      final SyncMessage layerUpdate = SyncMessage.layerUpdate(
        roomCode: 'K7M9PQ',
        senderId: 'lenovo-tab',
        action: LayerUpdateAction.update,
        layer: sampleLayer,
        timestamp: 2000,
      );
      final SyncMessage decodedLayer = SyncMessage.fromJsonString(
        layerUpdate.toJsonString(),
      );
      expect(decodedLayer.type, equals(SyncMessageType.layerUpdate));
      expect(decodedLayer.layerActionPayload, equals(LayerUpdateAction.update));
      expect(decodedLayer.layerPayload, equals(sampleLayer));

      final SyncMessage undo = SyncMessage.undo(
        roomCode: 'K7M9PQ',
        senderId: 'samsung-tab',
        authorId: 'samsung-tab',
        strokeId: 'stroke-42',
        timestamp: 2100,
      );
      final SyncMessage decodedUndo = SyncMessage.fromJsonString(
        undo.toJsonString(),
      );
      expect(decodedUndo.type, equals(SyncMessageType.undo));
      expect(decodedUndo.authorIdPayload, equals('samsung-tab'));
      expect(decodedUndo.strokeIdPayload, equals('stroke-42'));

      final SyncMessage redo = SyncMessage.redo(
        roomCode: 'K7M9PQ',
        senderId: 'samsung-tab',
        authorId: 'samsung-tab',
        strokeId: 'stroke-42',
        timestamp: 2200,
      );
      final SyncMessage decodedRedo = SyncMessage.fromJsonString(
        redo.toJsonString(),
      );
      expect(decodedRedo.type, equals(SyncMessageType.redo));
      expect(decodedRedo.authorIdPayload, equals('samsung-tab'));

      const CursorPresence cursor = CursorPresence(
        authorId: 'lenovo-tab',
        displayName: 'Lenovo Tab',
        color: Color(0xFFDC2626),
        x: 340.5,
        y: 220.25,
        isDrawing: true,
        isVisible: true,
        timestamp: 2300,
      );
      final SyncMessage presence = SyncMessage.cursorPresence(
        roomCode: 'K7M9PQ',
        senderId: 'lenovo-tab',
        cursor: cursor,
        timestamp: 2300,
      );
      final SyncMessage decodedPresence = SyncMessage.fromJsonString(
        presence.toJsonString(),
      );
      expect(decodedPresence.type, equals(SyncMessageType.cursorPresence));
      expect(decodedPresence.cursorPayload, equals(cursor));

      final SyncMessage fullSync = SyncMessage.fullStateSync(
        roomCode: 'K7M9PQ',
        senderId: 'samsung-tab',
        layers: const <DrawingLayer>[sampleLayer],
        strokes: <Stroke>[sampleStroke],
        hiddenStrokeIds: const <String>{'stroke-hidden'},
        timestamp: 2400,
      );
      final SyncMessage decodedFull = SyncMessage.fromJsonString(
        fullSync.toJsonString(),
      );
      expect(decodedFull.type, equals(SyncMessageType.fullStateSync));
      expect(decodedFull.layersPayload, equals(const <DrawingLayer>[sampleLayer]));
      expect(decodedFull.strokesPayload, equals(<Stroke>[sampleStroke]));
      expect(
        decodedFull.hiddenStrokeIdsPayload,
        equals(const <String>{'stroke-hidden'}),
      );
    });

    test('computes bounded exponential backoff delays for reconnection', () {
      final WebSocketSyncService service = WebSocketSyncService(
        localAuthorId: 'tablet-a',
        initialReconnectDelay: const Duration(milliseconds: 500),
        maxReconnectDelay: const Duration(seconds: 8),
      );
      addTearDown(service.dispose);

      expect(service.backoffDelayForAttempt(0), const Duration(milliseconds: 500));
      expect(service.backoffDelayForAttempt(1), const Duration(seconds: 1));
      expect(service.backoffDelayForAttempt(2), const Duration(seconds: 2));
      expect(service.backoffDelayForAttempt(3), const Duration(seconds: 4));
      expect(service.backoffDelayForAttempt(4), const Duration(seconds: 8));
      expect(service.backoffDelayForAttempt(8), const Duration(seconds: 8));
    });
  });
}
