import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/canvas.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/state.dart';
import 'package:trazo/sync/sync.dart';

Stroke _makeStroke({
  required String id,
  required List<Offset> offsets,
  String layerId = DrawingLayer.defaultLayerId,
  String authorId = 'tablet-a',
  double baseWidth = 4.0,
  int timestamp = 1000,
}) {
  return Stroke(
    id: id,
    layerId: layerId,
    authorId: authorId,
    color: const Color(0xFF1D4ED8),
    baseWidth: baseWidth,
    timestamp: timestamp,
    points: List<StrokePoint>.generate(
      offsets.length,
      (int i) => StrokePoint(
        x: offsets[i].dx,
        y: offsets[i].dy,
        pressure: 0.7,
        tilt: 0.0,
        timestamp: timestamp + i,
      ),
      growable: false,
    ),
  );
}

void main() {
  group('LassoGeometry polygon detection & handle hit-testing', () {
    const List<Offset> squareLasso = <Offset>[
      Offset(100, 100),
      Offset(300, 100),
      Offset(300, 300),
      Offset(100, 300),
    ];

    test('isPointInPolygon classifies interior and exterior points accurately', () {
      expect(
        LassoGeometry.isPointInPolygon(const Offset(200, 200), squareLasso),
        isTrue,
      );
      expect(
        LassoGeometry.isPointInPolygon(const Offset(50, 200), squareLasso),
        isFalse,
      );
      expect(
        LassoGeometry.isPointInPolygon(const Offset(350, 350), squareLasso),
        isFalse,
      );
      // Degenerate polygon (<3 vertices) never contains any point.
      expect(
        LassoGeometry.isPointInPolygon(
          const Offset(10, 10),
          const <Offset>[Offset(0, 0), Offset(20, 20)],
        ),
        isFalse,
      );
    });

    test('findStrokesInPolygon selects only matching active-layer strokes inside lasso', () {
      final Stroke insideActiveLayer = _makeStroke(
        id: 'inside-active',
        offsets: const <Offset>[Offset(150, 150), Offset(220, 240)],
        layerId: 'layer-1',
      );
      final Stroke outsideActiveLayer = _makeStroke(
        id: 'outside-active',
        offsets: const <Offset>[Offset(400, 400), Offset(460, 450)],
        layerId: 'layer-1',
      );
      final Stroke insideOtherLayer = _makeStroke(
        id: 'inside-other',
        offsets: const <Offset>[Offset(180, 180), Offset(210, 210)],
        layerId: 'layer-2',
      );
      // 2-point QuickShape line whose endpoints lie outside the lasso while
      // its midpoint crosses right through the middle of the lasso.
      final Stroke crossingLine = _makeStroke(
        id: 'crossing-line',
        offsets: const <Offset>[Offset(50, 200), Offset(350, 200)],
        layerId: 'layer-1',
      );

      final List<Stroke> selected = LassoGeometry.findStrokesInPolygon(
        strokes: <Stroke>[
          insideActiveLayer,
          outsideActiveLayer,
          insideOtherLayer,
          crossingLine,
        ],
        polygon: squareLasso,
        layerId: 'layer-1',
      );

      expect(
        selected.map<String>((Stroke s) => s.id),
        equals(<String>['inside-active', 'crossing-line']),
      );
    });

    test('hitTestTransformBox identifies rotate, corner scale, move, and none', () {
      const Rect bounds = Rect.fromLTWH(100, 100, 100, 100);
      final StrokeTransform transform = StrokeTransform.identity(
        pivot: bounds.center,
      );

      // Top rotation handle at (150, 100 - 34) = (150, 66).
      expect(
        LassoGeometry.hitTestTransformBox(
          scenePoint: const Offset(150, 66),
          bounds: bounds,
          transform: transform,
        ),
        equals(TransformHandleHit.rotate),
      );

      // Top-left corner scale handle at (100, 100).
      expect(
        LassoGeometry.hitTestTransformBox(
          scenePoint: const Offset(102, 98),
          bounds: bounds,
          transform: transform,
        ),
        equals(TransformHandleHit.scaleTopLeft),
      );

      // Bottom-right corner scale handle at (200, 200).
      expect(
        LassoGeometry.hitTestTransformBox(
          scenePoint: const Offset(200, 200),
          bounds: bounds,
          transform: transform,
        ),
        equals(TransformHandleHit.scaleBottomRight),
      );

      // Center interior -> move.
      expect(
        LassoGeometry.hitTestTransformBox(
          scenePoint: const Offset(150, 150),
          bounds: bounds,
          transform: transform,
        ),
        equals(TransformHandleHit.move),
      );

      // Far outside -> none.
      expect(
        LassoGeometry.hitTestTransformBox(
          scenePoint: const Offset(400, 400),
          bounds: bounds,
          transform: transform,
        ),
        equals(TransformHandleHit.none),
      );
    });
  });

  group('StrokeTransform geometry & JSON serialization', () {
    test('translates, scales (including baseWidth), and rotates stroke points accurately', () {
      final Stroke original = _makeStroke(
        id: 's-1',
        offsets: const <Offset>[Offset(100, 100), Offset(200, 100)],
        baseWidth: 4.0,
      );
      // Pivot at (150, 100): endpoints are (-50, 0) and (+50, 0) from pivot.
      // Scale 2x -> (-100, 0) and (+100, 0).
      // Rotate +90° clockwise (pi/2) -> (0, -100) and (0, +100).
      // Translate (+20, +30) -> pivot moves to (170, 130) -> endpoints (170, 30) and (170, 230).
      const StrokeTransform transform = StrokeTransform(
        pivotX: 150,
        pivotY: 100,
        translateX: 20,
        translateY: 30,
        scale: 2.0,
        rotation: math.pi / 2.0,
      );

      final Stroke transformed = transform.applyToStroke(original);

      expect(transformed.id, equals('s-1'));
      expect(transformed.baseWidth, closeTo(8.0, 1e-6));
      expect(transformed.points[0].x, closeTo(170.0, 1e-5));
      expect(transformed.points[0].y, closeTo(30.0, 1e-5));
      expect(transformed.points[1].x, closeTo(170.0, 1e-5));
      expect(transformed.points[1].y, closeTo(230.0, 1e-5));

      // Inverse transform maps transformed points cleanly back to originals.
      final Offset inv0 = transform.inverseTransformPoint(
        transformed.points[0].offset,
      );
      expect(inv0.dx, closeTo(100.0, 1e-5));
      expect(inv0.dy, closeTo(100.0, 1e-5));

      // JSON round-trip of transformed Stroke preserves exact geometry.
      final Stroke fromJson = Stroke.fromJson(
        jsonDecode(jsonEncode(transformed.toJson())) as Map<String, dynamic>,
      );
      expect(fromJson, equals(transformed));
    });

    test('StrokeTransform, StrokeBatchOperation, and SyncMessage.strokeBatch round-trip JSON', () {
      final Stroke before = _makeStroke(
        id: 's-json',
        offsets: const <Offset>[Offset(10, 20), Offset(40, 20)],
      );
      const StrokeTransform tf = StrokeTransform(
        pivotX: 25,
        pivotY: 20,
        translateX: 50,
        translateY: -15,
        scale: 1.5,
        rotation: 0.4,
      );
      final Stroke after = tf.applyToStroke(before);

      final StrokeBatchOperation batch = StrokeBatchOperation(
        id: StrokeBatchOperation.generateId(),
        authorId: 'tablet-a',
        kind: StrokeBatchKind.transform,
        beforeStrokes: <Stroke>[before],
        afterStrokes: <Stroke>[after],
        transform: tf,
        timestamp: 9999,
      );

      final SyncMessage msg = SyncMessage.strokeBatch(
        roomCode: 'XYZ123',
        senderId: 'tablet-a',
        operation: batch,
        timestamp: 10000,
      );

      final SyncMessage decoded = SyncMessage.fromJsonString(msg.toJsonString());
      expect(decoded.type, equals(SyncMessageType.strokeBatch));
      expect(decoded.strokeBatchPayload, equals(batch));
      expect(decoded.strokeBatchPayload!.transform, equals(tf));
    });
  });

  group('DrawingHistory & Sync Undo/Redo for Lasso Batch Operations', () {
    test('reverts and reapplies transform, duplicate, and delete per authorId', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'alice');
      final Stroke aliceStroke = _makeStroke(
        id: 's-alice',
        authorId: 'alice',
        offsets: const <Offset>[Offset(100, 100), Offset(160, 100)],
        baseWidth: 4.0,
        timestamp: 100,
      );
      final Stroke bobStroke = _makeStroke(
        id: 's-bob',
        authorId: 'bob',
        offsets: const <Offset>[Offset(300, 300), Offset(360, 300)],
        baseWidth: 4.0,
        timestamp: 200,
      );

      history
        ..recordStroke(aliceStroke)
        ..recordStroke(bobStroke);

      // 1. Alice translates & scales her stroke by +40x, 2x scale.
      const StrokeTransform tf = StrokeTransform(
        pivotX: 130,
        pivotY: 100,
        translateX: 40,
        translateY: 10,
        scale: 2.0,
      );
      final Stroke transformedAlice = tf.applyToStroke(aliceStroke);
      history.recordStrokeBatch(
        StrokeBatchOperation(
          id: 'batch-tf-1',
          authorId: 'alice',
          kind: StrokeBatchKind.transform,
          beforeStrokes: <Stroke>[aliceStroke],
          afterStrokes: <Stroke>[transformedAlice],
          transform: tf,
          timestamp: 300,
        ),
      );

      Stroke currentAlice() =>
          history.strokes.firstWhere((Stroke s) => s.id == 's-alice');
      expect(currentAlice().baseWidth, closeTo(8.0, 1e-6));
      expect(currentAlice().points.first.x, closeTo(110.0, 1e-5));
      expect(currentAlice().points.first.y, closeTo(110.0, 1e-5));

      // Alice undoes transform -> exact original coordinates & width restored!
      final HistoryOperationOutcome? undoneTf = history.undoOperation(
        authorId: 'alice',
      );
      expect(undoneTf?.isBatch, isTrue);
      expect(currentAlice(), equals(aliceStroke));
      // Bob's stroke is completely untouched.
      expect(
        history.strokes.firstWhere((Stroke s) => s.id == 's-bob'),
        equals(bobStroke),
      );

      // Alice redoes transform -> transformed coordinates & width re-applied!
      final HistoryOperationOutcome? redoneTf = history.redoOperation(
        authorId: 'alice',
      );
      expect(redoneTf?.isBatch, isTrue);
      expect(currentAlice(), equals(transformedAlice));

      // 2. Alice duplicates her transformed stroke.
      final Stroke duplicateAlice = transformedAlice.copyWith(
        id: 's-alice-dup',
        timestamp: 400,
      );
      history.recordStrokeBatch(
        StrokeBatchOperation(
          id: 'batch-dup-1',
          authorId: 'alice',
          kind: StrokeBatchKind.duplicate,
          afterStrokes: <Stroke>[duplicateAlice],
          timestamp: 401,
        ),
      );
      expect(history.strokes, hasLength(3));

      // Undo duplicate -> duplicate disappears; redo -> reappears.
      history.undoOperation(authorId: 'alice');
      expect(history.strokes, hasLength(2));
      history.redoOperation(authorId: 'alice');
      expect(history.strokes, hasLength(3));

      // 3. Alice deletes her duplicate.
      history.recordStrokeBatch(
        StrokeBatchOperation(
          id: 'batch-del-1',
          authorId: 'alice',
          kind: StrokeBatchKind.delete,
          beforeStrokes: <Stroke>[duplicateAlice],
          timestamp: 500,
        ),
      );
      expect(history.strokes, hasLength(2));

      // Undo delete -> duplicate restored!
      history.undoOperation(authorId: 'alice');
      expect(history.strokes, hasLength(3));
    });

    test('synchronizes lasso transform and remote undo across two connected tablets', () async {
      final InMemorySyncHub hub = InMemorySyncHub();
      final InMemorySyncService syncA = InMemorySyncService(
        localAuthorId: 'tablet-a',
        hub: hub,
      );
      final InMemorySyncService syncB = InMemorySyncService(
        localAuthorId: 'tablet-b',
        hub: hub,
      );

      final DrawingController ctrlA = DrawingController(
        defaultAuthorId: 'tablet-a',
      );
      final DrawingController ctrlB = DrawingController(
        defaultAuthorId: 'tablet-b',
      );
      final LayerManager layersA = LayerManager();
      final LayerManager layersB = LayerManager();

      final CanvasSyncCoordinator coordA = CanvasSyncCoordinator(
        syncService: syncA,
        drawingController: ctrlA,
        layerManager: layersA,
      );
      final CanvasSyncCoordinator coordB = CanvasSyncCoordinator(
        syncService: syncB,
        drawingController: ctrlB,
        layerManager: layersB,
      );

      addTearDown(() async {
        coordA.dispose();
        coordB.dispose();
        ctrlA.dispose();
        ctrlB.dispose();
        layersA.dispose();
        layersB.dispose();
        await syncA.dispose();
        await syncB.dispose();
      });

      final SyncSessionInfo roomInfo = await syncA.createRoom();
      await syncB.joinRoom(
        roomCode: roomInfo.roomCode!,
        serverUrl: roomInfo.serverUrl!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final Stroke s = _makeStroke(
        id: 'sync-s1',
        authorId: 'tablet-a',
        offsets: const <Offset>[Offset(50, 50), Offset(100, 50)],
      );
      ctrlA.addStroke(s);
      coordA.notifyLocalStrokeEnd(s);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrlB.strokes, hasLength(1));

      // Tablet A translates the stroke by (+60, +40) and broadcasts batch op.
      const StrokeTransform tf = StrokeTransform(
        pivotX: 75,
        pivotY: 50,
        translateX: 60,
        translateY: 40,
      );
      final Stroke moved = tf.applyToStroke(s);
      final StrokeBatchOperation op = StrokeBatchOperation(
        id: 'sync-batch-1',
        authorId: 'tablet-a',
        kind: StrokeBatchKind.transform,
        beforeStrokes: <Stroke>[s],
        afterStrokes: <Stroke>[moved],
        transform: tf,
        timestamp: 2000,
      );
      ctrlA.applyStrokeBatch(op);
      coordA.notifyLocalStrokeBatch(op);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ctrlB.strokes.first.points.first.x, closeTo(110.0, 1e-5));
      expect(ctrlB.strokes.first.points.first.y, closeTo(90.0, 1e-5));

      // Tablet A undoes the transform -> Tablet B reverts cleanly too!
      final HistoryOperationOutcome? undone = ctrlA.undoOperation();
      coordA.notifyLocalUndo(authorId: 'tablet-a', strokeId: undone!.id);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ctrlB.strokes.first.points.first.x, closeTo(50.0, 1e-5));
      expect(ctrlB.strokes.first.points.first.y, closeTo(50.0, 1e-5));
    });
  });
}
