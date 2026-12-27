import 'dart:io' show Directory;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/drawing_controller.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/state.dart';
import 'package:trazo/sync/sync.dart';

Stroke _makeStroke({
  required String id,
  required String authorId,
  required int timestamp,
  String layerId = DrawingLayer.defaultLayerId,
}) {
  return Stroke(
    id: id,
    authorId: authorId,
    layerId: layerId,
    points: <StrokePoint>[
      StrokePoint(
        x: 15,
        y: 25,
        pressure: 0.6,
        tilt: 0.1,
        timestamp: timestamp,
      ),
    ],
    color: const Color(0xFF16A34A),
    baseWidth: 4.0,
    brushType: BrushType.pen,
    timestamp: timestamp,
  );
}

void main() {
  group('OfflineSyncQueue persistence & idempotency', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('trazo_queue_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists queued messages to disk, ignores cursors, compacts deltas, and deduplicates', () async {
      final FileOfflineQueueStore store = FileOfflineQueueStore(
        directoryProvider: () async => tempDir,
      );
      final OfflineSyncQueue queue = OfflineSyncQueue(store: store);

      final Stroke s1 = _makeStroke(
        id: 'offline-s1',
        authorId: 'samsung-tab',
        timestamp: 1000,
      );

      // Ephemeral cursor presence is never queued.
      expect(
        await queue.enqueue(
          SyncMessage.cursorPresence(
            roomCode: 'ROOM01',
            senderId: 'samsung-tab',
            cursor: const CursorPresence(
              authorId: 'samsung-tab',
              displayName: 'Tab',
              color: Color(0xFF000000),
              x: 10,
              y: 10,
              timestamp: 1000,
            ),
          ),
        ),
        isFalse,
      );

      // Enqueue start + delta + end -> compacted into single idempotent stroke_end.
      await queue.enqueue(
        SyncMessage.strokeStart(
          roomCode: 'ROOM01',
          senderId: 'samsung-tab',
          stroke: s1,
        ),
      );
      await queue.enqueue(
        SyncMessage.strokePointsDelta(
          roomCode: 'ROOM01',
          senderId: 'samsung-tab',
          strokeId: s1.id,
          points: s1.points,
        ),
      );
      await queue.enqueue(
        SyncMessage.strokeEnd(
          roomCode: 'ROOM01',
          senderId: 'samsung-tab',
          strokeId: s1.id,
          finalStroke: s1,
        ),
      );
      // Duplicate stroke_end with same stroke ID is ignored.
      expect(
        await queue.enqueue(
          SyncMessage.strokeEnd(
            roomCode: 'ROOM01',
            senderId: 'samsung-tab',
            strokeId: s1.id,
            finalStroke: s1,
          ),
        ),
        isFalse,
      );
      expect(queue.length, equals(1));
      queue.dispose();

      // Simulate app restart with a fresh OfflineSyncQueue reading the same store.
      final OfflineSyncQueue reloaded = OfflineSyncQueue(store: store);
      addTearDown(reloaded.dispose);
      await reloaded.load();

      expect(reloaded.length, equals(1));
      expect(reloaded.pendingEntries.first.message.type, equals(SyncMessageType.strokeEnd));
      expect(reloaded.pendingEntries.first.message.strokeIdPayload, equals('offline-s1'));
    });

    test('enqueues offline edits and drains them in order upon reconnecting without duplicates', () async {
      final InMemorySyncHub hub = InMemorySyncHub();

      final InMemorySyncService syncA = InMemorySyncService(
        localAuthorId: 'samsung-tab',
        hub: hub,
      );
      final DrawingHistory historyA = DrawingHistory(
        defaultAuthorId: 'samsung-tab',
      );
      final DrawingController controllerA = DrawingController(history: historyA);
      final LayerManager layersA = LayerManager();
      final OfflineSyncQueue queueA = OfflineSyncQueue(
        store: FileOfflineQueueStore(directoryProvider: () async => tempDir),
      );
      final CanvasSyncCoordinator coordA = CanvasSyncCoordinator(
        syncService: syncA,
        drawingController: controllerA,
        layerManager: layersA,
        offlineQueue: queueA,
      );

      final InMemorySyncService syncB = InMemorySyncService(
        localAuthorId: 'lenovo-tab',
        hub: hub,
      );
      final DrawingHistory historyB = DrawingHistory(
        defaultAuthorId: 'lenovo-tab',
      );
      final DrawingController controllerB = DrawingController(history: historyB);
      final LayerManager layersB = LayerManager();
      final CanvasSyncCoordinator coordB = CanvasSyncCoordinator(
        syncService: syncB,
        drawingController: controllerB,
        layerManager: layersB,
      );

      addTearDown(() async {
        coordA.dispose();
        coordB.dispose();
        queueA.dispose();
        await syncA.dispose();
        await syncB.dispose();
        controllerA.dispose();
        controllerB.dispose();
        historyA.dispose();
        historyB.dispose();
        layersA.dispose();
        layersB.dispose();
      });

      // Tablet B hosts room while Tablet A is OFFLINE.
      final SyncSessionInfo hostInfo = await syncB.createRoom(
        roomCode: 'OFF123',
      );

      // Tablet A creates a layer and draws two strokes while offline.
      final DrawingLayer offlineLayer = layersA.createLayer(name: 'Offline');
      coordA.notifyLocalLayerUpdate(
        action: LayerUpdateAction.create,
        layer: offlineLayer,
      );

      final Stroke s1 = _makeStroke(
        id: 'off-stroke-1',
        authorId: 'samsung-tab',
        layerId: offlineLayer.id,
        timestamp: 2000,
      );
      final Stroke s2 = _makeStroke(
        id: 'off-stroke-2',
        authorId: 'samsung-tab',
        layerId: offlineLayer.id,
        timestamp: 2100,
      );
      controllerA.addStroke(s1);
      coordA.notifyLocalStrokeEnd(s1);
      controllerA.addStroke(s2);
      coordA.notifyLocalStrokeEnd(s2);

      // Allow async disk persistence of enqueue calls.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(coordA.pendingOfflineCount, equals(3));
      expect(historyB.strokes, isEmpty);

      // Tablet A reconnects to the room -> offline queue drains automatically!
      await syncA.joinRoom(
        roomCode: 'OFF123',
        serverUrl: hostInfo.serverUrl!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(coordA.pendingOfflineCount, equals(0));
      expect(layersB.getById(offlineLayer.id)?.name, equals('Offline'));
      expect(
        historyB.strokes.map((Stroke s) => s.id).toList(),
        equals(<String>['off-stroke-1', 'off-stroke-2']),
      );

      // Calling flush again or receiving duplicate stroke_end never duplicates.
      expect(await coordA.flushOfflineQueue(), equals(0));
      await syncA.send(
        SyncMessage.strokeEnd(
          roomCode: 'OFF123',
          senderId: 'samsung-tab',
          strokeId: s1.id,
          finalStroke: s1,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(historyB.strokes, hasLength(2));
    });
  });
}
