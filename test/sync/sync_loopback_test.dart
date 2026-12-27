import 'dart:ui' show Color, Offset;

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
  List<StrokePoint>? points,
}) {
  return Stroke(
    id: id,
    authorId: authorId,
    layerId: layerId,
    points:
        points ??
        <StrokePoint>[
          StrokePoint(
            x: 10,
            y: 20,
            pressure: 0.5,
            tilt: 0.0,
            timestamp: timestamp,
          ),
        ],
    color: const Color(0xFF1A1A1A),
    baseWidth: 3.5,
    brushType: BrushType.pen,
    timestamp: timestamp,
  );
}

void main() {
  group('Deterministic concurrent stroke conflict resolution', () {
    test('converges to identical order regardless of arrival order', () {
      final DrawingHistory tabletA = DrawingHistory(defaultAuthorId: 'alice');
      final DrawingHistory tabletB = DrawingHistory(defaultAuthorId: 'bob');
      addTearDown(tabletA.dispose);
      addTearDown(tabletB.dispose);

      // Concurrent strokes with identical timestamps and out-of-order arrivals.
      final Stroke sAlice2 = _makeStroke(
        id: 'stroke-a-2',
        authorId: 'alice',
        timestamp: 5000,
      );
      final Stroke sBob1 = _makeStroke(
        id: 'stroke-b-1',
        authorId: 'bob',
        timestamp: 5000,
      );
      final Stroke sEarlier = _makeStroke(
        id: 'stroke-0',
        authorId: 'bob',
        timestamp: 4500,
      );
      final Stroke sAlice1 = _makeStroke(
        id: 'stroke-a-1',
        authorId: 'alice',
        timestamp: 5000,
      );

      // Tablet A receives in order: sAlice2, sBob1, sEarlier, sAlice1.
      tabletA.recordStroke(sAlice2);
      tabletA.recordStroke(sBob1);
      tabletA.recordStroke(sEarlier);
      tabletA.recordStroke(sAlice1);

      // Tablet B receives in reverse order: sAlice1, sEarlier, sBob1, sAlice2.
      tabletB.recordStroke(sAlice1);
      tabletB.recordStroke(sEarlier);
      tabletB.recordStroke(sBob1);
      tabletB.recordStroke(sAlice2);

      final List<Stroke> expectedOrder = <Stroke>[
        sEarlier, // timestamp 4500
        sAlice1, // timestamp 5000, author 'alice', id 'stroke-a-1'
        sAlice2, // timestamp 5000, author 'alice', id 'stroke-a-2'
        sBob1, // timestamp 5000, author 'bob', id 'stroke-b-1'
      ];

      expect(tabletA.strokes, equals(expectedOrder));
      expect(tabletB.strokes, equals(expectedOrder));
    });
  });

  group('Two-client loopback SyncService simulation', () {
    test(
      'synchronizes strokes with batched deltas, layer_update, undo/redo by authorId, cursors, and full_state_sync',
      () async {
        final InMemorySyncHub hub = InMemorySyncHub();

        // Tablet A (Samsung Galaxy Tab)
        final InMemorySyncService syncA = InMemorySyncService(
          localAuthorId: 'samsung-tab',
          hub: hub,
        );
        final DrawingHistory historyA = DrawingHistory(
          defaultAuthorId: 'samsung-tab',
        );
        final DrawingController controllerA = DrawingController(
          history: historyA,
        );
        final LayerManager layersA = LayerManager();
        final CanvasSyncCoordinator coordA = CanvasSyncCoordinator(
          syncService: syncA,
          drawingController: controllerA,
          layerManager: layersA,
          localDisplayName: 'Galaxy Tab',
          deltaFlushInterval: const Duration(milliseconds: 10),
          cursorThrottleInterval: Duration.zero,
        );

        // Tablet B (Lenovo Tab)
        final InMemorySyncService syncB = InMemorySyncService(
          localAuthorId: 'lenovo-tab',
          hub: hub,
        );
        final DrawingHistory historyB = DrawingHistory(
          defaultAuthorId: 'lenovo-tab',
        );
        final DrawingController controllerB = DrawingController(
          history: historyB,
        );
        final LayerManager layersB = LayerManager();
        final CanvasSyncCoordinator coordB = CanvasSyncCoordinator(
          syncService: syncB,
          drawingController: controllerB,
          layerManager: layersB,
          localDisplayName: 'Lenovo Tab',
          deltaFlushInterval: const Duration(milliseconds: 10),
          cursorThrottleInterval: Duration.zero,
        );

        addTearDown(() async {
          coordA.dispose();
          coordB.dispose();
          await syncA.dispose();
          await syncB.dispose();
          controllerA.dispose();
          controllerB.dispose();
          historyA.dispose();
          historyB.dispose();
          layersA.dispose();
          layersB.dispose();
        });

        // 1. Tablet A creates a room and draws an initial stroke BEFORE Tablet B joins.
        final SyncSessionInfo hostInfo = await syncA.createRoom(
          roomCode: 'TRZ42A',
        );
        expect(hostInfo.isConnected, isTrue);
        expect(hostInfo.participantCount, equals(1));

        final Stroke preJoinStroke = _makeStroke(
          id: 'pre-join-1',
          authorId: 'samsung-tab',
          timestamp: 1000,
        );
        controllerA.addStroke(preJoinStroke);

        // 2. Tablet B joins -> automatic `full_state_sync` syncs pre-join state!
        final SyncSessionInfo guestInfo = await syncB.joinRoom(
          roomCode: 'TRZ42A',
          serverUrl: hostInfo.serverUrl!,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(guestInfo.isConnected, isTrue);
        expect(syncA.sessionInfo.participantCount, equals(2));
        expect(syncB.sessionInfo.participantCount, equals(2));
        expect(syncB.sessionInfo.statusLabel, equals('Conectado (2/2)'));
        expect(historyB.strokes, equals(<Stroke>[preJoinStroke]));

        // 3. Tablet A creates a new layer and updates its opacity -> syncs to Tablet B.
        final DrawingLayer newLayer = layersA.createLayer(name: 'Boceto');
        coordA.notifyLocalLayerUpdate(
          action: LayerUpdateAction.create,
          layer: newLayer,
        );
        layersA.setOpacity(newLayer.id, 0.6);
        coordA.notifyLocalLayerUpdate(
          action: LayerUpdateAction.update,
          layer: layersA.getById(newLayer.id),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(layersB.getById(newLayer.id), isNotNull);
        expect(layersB.getById(newLayer.id)!.name, equals('Boceto'));
        expect(layersB.getById(newLayer.id)!.opacity, closeTo(0.6, 0.0001));

        // 4. Tablet A draws a live stroke with incremental points (delta batching).
        const StrokePoint p0 = StrokePoint(
          x: 20,
          y: 20,
          pressure: 0.4,
          tilt: 0.1,
          timestamp: 2000,
        );
        const StrokePoint p1 = StrokePoint(
          x: 40,
          y: 35,
          pressure: 0.6,
          tilt: 0.1,
          timestamp: 2010,
        );
        const StrokePoint p2 = StrokePoint(
          x: 65,
          y: 50,
          pressure: 0.8,
          tilt: 0.1,
          timestamp: 2020,
        );
        controllerA.startStroke(
          id: 'live-a-1',
          authorId: 'samsung-tab',
          layerId: newLayer.id,
          color: const Color(0xFF2563EB),
          baseWidth: 4.0,
          initialPoint: p0,
        );
        coordA.notifyLocalStrokeStart(controllerA.activeStroke!);
        controllerA.appendPoint(p1);
        coordA.notifyLocalStrokePoint('live-a-1', p1);
        controllerA.appendPoint(p2);
        coordA.notifyLocalStrokePoint('live-a-1', p2);

        // Wait for throttled delta flush -> Tablet B shows live remote stroke preview!
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(controllerB.remoteActiveStrokes, hasLength(1));
        expect(controllerB.remoteActiveStrokes.first.points, hasLength(3));

        final Stroke finishedA = controllerA.endStroke()!;
        coordA.notifyLocalStrokeEnd(finishedA);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(controllerB.remoteActiveStrokes, isEmpty);
        expect(historyB.strokes.map((Stroke s) => s.id), contains('live-a-1'));

        // 5. Tablet B draws a stroke concurrently -> syncs to Tablet A.
        final Stroke strokeB = _makeStroke(
          id: 'stroke-b-1',
          authorId: 'lenovo-tab',
          layerId: newLayer.id,
          timestamp: 3000,
        );
        controllerB.addStroke(strokeB);
        coordB.notifyLocalStrokeStart(strokeB);
        coordB.notifyLocalStrokeEnd(strokeB);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(historyA.strokes, equals(historyB.strokes));
        expect(historyA.strokes, hasLength(3));

        // 6. Tablet A performs undo -> ONLY samsung-tab's last stroke is undone
        // on BOTH tablets; lenovo-tab's stroke remains untouched!
        final Stroke? undoneA = controllerA.undo();
        expect(undoneA?.id, equals('live-a-1'));
        coordA.notifyLocalUndo(
          authorId: 'samsung-tab',
          strokeId: undoneA!.id,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          historyA.strokes.map((Stroke s) => s.id).toList(),
          equals(<String>['pre-join-1', 'stroke-b-1']),
        );
        expect(historyB.strokes, equals(historyA.strokes));

        // 7. Tablet A performs redo -> restored in exact deterministic order on both!
        final Stroke? redoneA = controllerA.redo();
        expect(redoneA?.id, equals('live-a-1'));
        coordA.notifyLocalRedo(
          authorId: 'samsung-tab',
          strokeId: redoneA!.id,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          historyA.strokes.map((Stroke s) => s.id).toList(),
          equals(<String>['pre-join-1', 'live-a-1', 'stroke-b-1']),
        );
        expect(historyB.strokes, equals(historyA.strokes));

        // 8. Cursor presence broadcast from Tablet B -> visible on Tablet A.
        coordB.notifyLocalCursor(
          scenePosition: const Offset(150, 240),
          isDrawing: true,
          color: const Color(0xFFDC2626),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(coordA.remoteCursors, hasLength(1));
        expect(coordA.remoteCursors.first.displayName, equals('Lenovo Tab'));
        expect(coordA.remoteCursors.first.offset, equals(const Offset(150, 240)));
      },
    );

    test(
      'connects two real WebSocketSyncService clients over embedded LocalRoomServer',
      () async {
        final WebSocketSyncService host = WebSocketSyncService(
          localAuthorId: 'host-tab',
        );
        final WebSocketSyncService guest = WebSocketSyncService(
          localAuthorId: 'guest-tab',
        );
        addTearDown(() async {
          await guest.dispose();
          await host.dispose();
        });

        final SyncSessionInfo hostInfo = await host.createRoom(
          roomCode: 'WS789B',
        );
        expect(hostInfo.isConnected, isTrue);
        expect(hostInfo.serverUrl, isNotNull);

        final List<SyncMessage> receivedByGuest = <SyncMessage>[];
        final sub = guest.incomingMessages.listen(receivedByGuest.add);
        addTearDown(sub.cancel);

        final SyncSessionInfo guestInfo = await guest.joinRoom(
          roomCode: 'WS789B',
          serverUrl: hostInfo.serverUrl!,
        );
        expect(guestInfo.isConnected, isTrue);

        await host.send(
          SyncMessage.undo(
            roomCode: 'WS789B',
            senderId: 'host-tab',
            authorId: 'host-tab',
            strokeId: 's-99',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));

        expect(
          receivedByGuest.any(
            (SyncMessage m) =>
                m.type == SyncMessageType.undo && m.strokeIdPayload == 's-99',
          ),
          isTrue,
        );
      },
    );
  });
}
