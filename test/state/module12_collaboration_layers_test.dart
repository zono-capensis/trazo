import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show Color, Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/canvas.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/state.dart';
import 'package:trazo/sync/sync.dart';

Stroke _buildStroke({
  required String id,
  required String layerId,
  required List<Offset> points,
  String authorId = 'tablet-a',
  Color color = const Color(0xFF1E40AF),
  double baseWidth = 5.0,
  BrushType brushType = BrushType.pencil,
  int timestamp = 1000,
}) {
  return Stroke(
    id: id,
    layerId: layerId,
    authorId: authorId,
    color: color,
    baseWidth: baseWidth,
    brushType: brushType,
    opacity: 0.85,
    timestamp: timestamp,
    points: List<StrokePoint>.generate(
      points.length,
      (int i) => StrokePoint(
        x: points[i].dx,
        y: points[i].dy,
        pressure: 0.65,
        tilt: 0.0,
        timestamp: timestamp + i,
      ),
      growable: false,
    ),
  );
}

void main() {
  group('Personal vs. Shared layers & JSON backward compatibility', () {
    test('serializes ownerId/isShared and deserializes legacy JSON cleanly', () {
      const DrawingLayer personal = DrawingLayer(
        id: 'layer-personal',
        name: 'Boceto privado',
        order: 1,
        ownerId: 'samsung-s11',
        isShared: false,
      );

      final Map<String, dynamic> encoded =
          jsonDecode(jsonEncode(personal.toJson())) as Map<String, dynamic>;
      expect(encoded['ownerId'], equals('samsung-s11'));
      expect(encoded['isShared'], isFalse);

      final DrawingLayer restored = DrawingLayer.fromJson(encoded);
      expect(restored, equals(personal));
      expect(restored.isPersonal, isTrue);
      expect(restored.canBeEditedBy('samsung-s11'), isTrue);
      expect(restored.canBeEditedBy('lenovo-tab'), isFalse);

      // Legacy JSON missing `ownerId` and `isShared` must default to shared.
      final DrawingLayer legacy = DrawingLayer.fromJson(<String, dynamic>{
        'id': 'legacy-layer',
        'name': 'Capa antigua',
        'isVisible': true,
        'isLocked': false,
        'opacity': 1.0,
        'order': 0,
        'isTemplateLayer': false,
      });
      expect(legacy.ownerId, isNull);
      expect(legacy.isShared, isTrue);
      expect(legacy.isPersonal, isFalse);
      expect(legacy.canBeEditedBy('samsung-s11'), isTrue);
      expect(legacy.canBeEditedBy('lenovo-tab'), isTrue);
    });

    test('enforces editing permissions and prevents non-owner sharing takeover', () {
      final LayerManager manager = LayerManager();
      final String id = manager.activeLayerId;

      // Default layer is shared -> both users can edit.
      expect(manager.blockReasonForAuthor('tablet-a'), isNull);
      expect(manager.blockReasonForAuthor('tablet-b'), isNull);

      // Tablet A marks layer as personal ("Solo mía").
      expect(
        manager.toggleLayerSharing(id, requesterAuthorId: 'tablet-a'),
        isTrue,
      );
      expect(manager.activeLayer.isPersonal, isTrue);
      expect(manager.activeLayer.ownerId, equals('tablet-a'));

      // Owner can edit; collaborator is blocked with personalLayer reason.
      expect(manager.blockReasonForAuthor('tablet-a'), isNull);
      expect(
        manager.blockReasonForAuthor('tablet-b'),
        equals(LayerDrawBlockReason.personalLayer),
      );

      // Collaborator cannot unlock/switch ownership of Tablet A's personal layer.
      expect(
        manager.toggleLayerSharing(id, requesterAuthorId: 'tablet-b'),
        isFalse,
      );
      expect(manager.activeLayer.isPersonal, isTrue);

      // Owner can switch it back to shared.
      expect(
        manager.toggleLayerSharing(id, requesterAuthorId: 'tablet-a'),
        isTrue,
      );
      expect(manager.activeLayer.isShared, isTrue);
      expect(manager.activeLayer.ownerId, isNull);
      expect(manager.blockReasonForAuthor('tablet-b'), isNull);
    });

    test('propagates ownerId/isShared updates over SyncService layer_update', () async {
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

      final SyncSessionInfo room = await syncA.createRoom();
      await syncB.joinRoom(
        roomCode: room.roomCode!,
        serverUrl: room.serverUrl!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      layersA.toggleLayerSharing(
        layersA.activeLayerId,
        requesterAuthorId: 'tablet-a',
      );
      coordA.notifyLocalLayerUpdate(
        action: LayerUpdateAction.update,
        layer: layersA.activeLayer,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(layersB.activeLayer.isPersonal, isTrue);
      expect(layersB.activeLayer.ownerId, equals('tablet-a'));
      expect(
        layersB.blockReasonForAuthor('tablet-b'),
        equals(LayerDrawBlockReason.personalLayer),
      );
    });
  });

  group('Layer & stroke duplication', () {
    test('duplicates layer right above original and copies all strokes with new IDs without mutating original', () {
      final LayerManager layers = LayerManager();
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'tablet-a');

      final DrawingLayer layer1 = layers.activeLayer;
      layers.setOpacity(layer1.id, 0.72);
      layers.setBlendMode(layer1.id, LayerBlendMode.multiply);
      layers.setAlphaLock(layer1.id, true);

      final DrawingLayer topLayer = layers.createLayer(name: 'Capa superior');
      layers.selectLayer(layer1.id);

      final Stroke s1 = _buildStroke(
        id: 'orig-s1',
        layerId: layer1.id,
        points: const <Offset>[Offset(10, 20), Offset(40, 50)],
        color: const Color(0xFFDC2626),
        baseWidth: 7.0,
        brushType: BrushType.marker,
        timestamp: 100,
      );
      final Stroke s2 = _buildStroke(
        id: 'orig-s2',
        layerId: topLayer.id,
        points: const <Offset>[Offset(90, 90), Offset(120, 120)],
        timestamp: 200,
      );
      history
        ..recordStroke(s1)
        ..recordStroke(s2);

      // Duplicate layer1 -> inserted immediately above layer1 (order 1, below topLayer at order 2).
      final DrawingLayer? copy = layers.duplicateLayer(
        layer1.id,
        requesterAuthorId: 'tablet-a',
      );
      expect(copy, isNotNull);
      expect(copy!.id, isNot(equals(layer1.id)));
      expect(copy.name, equals('Capa 1 (copia)'));
      expect(copy.order, equals(1));
      expect(copy.opacity, equals(0.72));
      expect(copy.blendMode, equals(LayerBlendMode.multiply));
      expect(copy.alphaLock, isTrue);
      expect(layers.layers[0].id, equals(layer1.id));
      expect(layers.layers[1].id, equals(copy.id));
      expect(layers.layers[2].id, equals(topLayer.id));

      final StrokeBatchOperation? batch = history.duplicateStrokesForLayer(
        sourceLayerId: layer1.id,
        targetLayerId: copy.id,
        authorId: 'tablet-a',
      );
      expect(batch, isNotNull);
      expect(batch!.afterStrokes, hasLength(1));

      final Stroke copiedStroke = batch.afterStrokes.first;
      expect(copiedStroke.id, isNot(equals(s1.id)));
      expect(copiedStroke.layerId, equals(copy.id));
      expect(copiedStroke.color, equals(s1.color));
      expect(copiedStroke.baseWidth, equals(s1.baseWidth));
      expect(copiedStroke.brushType, equals(s1.brushType));
      expect(copiedStroke.points, equals(s1.points));

      // Original stroke & layer remain completely intact.
      expect(
        history.strokes.where((Stroke s) => s.layerId == layer1.id).single,
        equals(s1),
      );
      expect(
        history.strokes.where((Stroke s) => s.layerId == copy.id).single,
        equals(copiedStroke),
      );
      expect(layers.getById(layer1.id)!.name, equals('Capa 1'));

      // Undo reverts duplicated stroke without touching original stroke.
      history.undoOperation(authorId: 'tablet-a');
      expect(
        history.strokes.where((Stroke s) => s.layerId == copy.id),
        isEmpty,
      );
      expect(
        history.strokes.where((Stroke s) => s.layerId == layer1.id),
        hasLength(1),
      );
    });
  });

  group('Horizontal & Vertical Flip on StrokeTransform + Undo/Redo', () {
    test('mirrors stroke horizontally and vertically across bounding box center and reverts on undo', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'tablet-a');
      // Bounding center = (150, 150) for points (100, 120) -> (200, 180).
      final Stroke original = _buildStroke(
        id: 'flip-s1',
        layerId: DrawingLayer.defaultLayerId,
        points: const <Offset>[Offset(100, 120), Offset(200, 180)],
        timestamp: 500,
      );
      history.recordStroke(original);

      // 1. Horizontal flip: x -> 2*150 - x, y unchanged.
      const StrokeTransform flipH = StrokeTransform(
        pivotX: 150,
        pivotY: 150,
        flipHorizontal: true,
      );
      expect(flipH.isIdentity, isFalse);
      final Stroke flippedH = flipH.applyToStroke(original);
      expect(flippedH.points[0].x, closeTo(200.0, 1e-5));
      expect(flippedH.points[0].y, closeTo(120.0, 1e-5));
      expect(flippedH.points[1].x, closeTo(100.0, 1e-5));
      expect(flippedH.points[1].y, closeTo(180.0, 1e-5));

      // 2. Vertical flip: x unchanged, y -> 2*150 - y.
      const StrokeTransform flipV = StrokeTransform(
        pivotX: 150,
        pivotY: 150,
        flipVertical: true,
      );
      final Stroke flippedV = flipV.applyToStroke(original);
      expect(flippedV.points[0].x, closeTo(100.0, 1e-5));
      expect(flippedV.points[0].y, closeTo(180.0, 1e-5));
      expect(flippedV.points[1].x, closeTo(200.0, 1e-5));
      expect(flippedV.points[1].y, closeTo(120.0, 1e-5));

      // 3. JSON round-trip & legacy backward compatibility on StrokeTransform.
      final StrokeTransform decoded = StrokeTransform.fromJson(
        jsonDecode(jsonEncode(flipH.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, equals(flipH));
      final StrokeTransform legacyTf = StrokeTransform.fromJson(<String, dynamic>{
        'pivotX': 10,
        'pivotY': 20,
        'translateX': 0,
        'translateY': 0,
        'scale': 1.0,
        'rotation': 0.0,
      });
      expect(legacyTf.flipHorizontal, isFalse);
      expect(legacyTf.flipVertical, isFalse);

      // 4. Commit flipped stroke to history and verify Undo/Redo reverts cleanly.
      history.recordStrokeBatch(
        StrokeBatchOperation(
          id: 'batch-flip-h',
          authorId: 'tablet-a',
          kind: StrokeBatchKind.transform,
          beforeStrokes: <Stroke>[original],
          afterStrokes: <Stroke>[flippedH],
          transform: flipH,
          timestamp: 600,
        ),
      );
      expect(history.strokes.single.points[0].x, closeTo(200.0, 1e-5));

      history.undoOperation(authorId: 'tablet-a');
      expect(history.strokes.single, equals(original));

      history.redoOperation(authorId: 'tablet-a');
      expect(history.strokes.single, equals(flippedH));
    });
  });

  group('Sharing local project in collaborative room (full_state_sync)', () {
    test('sends complete layers and strokes to joining tablet', () async {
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

      // Local work done offline before sharing the project.
      final DrawingLayer personal = layersA.createLayer(
        name: 'Tinta A',
        ownerId: 'tablet-a',
        isShared: false,
      );
      final Stroke localStroke = _buildStroke(
        id: 'local-project-s1',
        layerId: personal.id,
        points: const <Offset>[Offset(40, 40), Offset(180, 120)],
      );
      ctrlA.addStroke(localStroke);

      // Tablet A shares local project into a room.
      final SyncSessionInfo room = await syncA.createRoom();
      coordA.broadcastFullState();

      // Tablet B joins with the 6-char room code -> receives full_state_sync!
      await syncB.joinRoom(
        roomCode: room.roomCode!,
        serverUrl: room.serverUrl!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(layersB.layers, hasLength(2));
      expect(layersB.getById(personal.id)?.isPersonal, isTrue);
      expect(layersB.getById(personal.id)?.ownerId, equals('tablet-a'));
      expect(ctrlB.strokes, hasLength(1));
      expect(ctrlB.strokes.single.id, equals('local-project-s1'));
    });
  });
}
