import 'dart:async' show StreamSubscription, Timer;
import 'dart:ui' show Color, Offset;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../canvas/drawing_controller.dart';
import '../models/drawing_layer.dart';
import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../state/layer_manager.dart';
import 'stroke_delta_batcher.dart';
import 'sync_message.dart';
import 'sync_service.dart';

/// Coordinates real-time synchronization between a transport-agnostic
/// [SyncService], [DrawingController], and [LayerManager].
///
/// Handles:
/// - Outbound `stroke_start`, throttled `stroke_points_delta` (~24 ms), and
///   `stroke_end`
/// - Outbound/inbound `layer_update`, per-author `undo`/`redo`, and
///   `full_state_sync`
/// - Live remote stylus/cursor presence with throttling and stale-cursor expiry
class CanvasSyncCoordinator extends ChangeNotifier {
  /// Creates a [CanvasSyncCoordinator].
  CanvasSyncCoordinator({
    required this.syncService,
    required this.drawingController,
    required this.layerManager,
    String localDisplayName = 'Tablet',
    Color localCursorColor = const Color(0xFF2563EB),
    Duration deltaFlushInterval = const Duration(milliseconds: 24),
    this.cursorThrottleInterval = const Duration(milliseconds: 32),
    this.cursorExpiryDuration = const Duration(seconds: 4),
  }) {
    _localDisplayName = localDisplayName;
    _localCursorColor = localCursorColor;
    _deltaBatcher = StrokeDeltaBatcher(
      flushInterval: deltaFlushInterval,
      onFlush: _sendPointsDelta,
    );
    _sessionSub = syncService.sessionStream.listen(_handleSessionChanged);
    _messageSub = syncService.incomingMessages.listen(_handleIncomingMessage);
  }

  /// Abstract sync transport (WebSocket or in-memory loopback).
  final SyncService syncService;

  /// Drawing controller managing local & remote active strokes + history.
  final DrawingController drawingController;

  /// Layer manager managing ordered drawing & template layers.
  final LayerManager layerManager;

  /// Minimum interval between outbound `cursor_presence` frames.
  final Duration cursorThrottleInterval;

  /// Inactivity timeout after which a remote cursor automatically fades out.
  final Duration cursorExpiryDuration;

  late final StrokeDeltaBatcher _deltaBatcher;
  StreamSubscription<SyncSessionInfo>? _sessionSub;
  StreamSubscription<SyncMessage>? _messageSub;

  final Map<String, CursorPresence> _remoteCursors = <String, CursorPresence>{};
  final Map<String, Timer> _cursorExpiryTimers = <String, Timer>{};

  late String _localDisplayName;
  late Color _localCursorColor;
  DateTime? _lastCursorSentAt;
  bool _disposed = false;

  /// Display name sent with outbound cursor presence frames.
  String get localDisplayName => _localDisplayName;

  /// Accent color sent with outbound cursor presence frames.
  Color get localCursorColor => _localCursorColor;

  /// Latest session snapshot from [syncService].
  SyncSessionInfo get sessionInfo => syncService.sessionInfo;

  /// Whether currently connected to a shared room.
  bool get isConnected => sessionInfo.isConnected;

  /// Active remote participant cursors currently visible on the canvas.
  List<CursorPresence> get remoteCursors => _remoteCursors.values
      .where((CursorPresence c) => c.isVisible)
      .toList(growable: false);

  /// Updates the local user's display name shown on remote cursors.
  void setLocalDisplayName(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _localDisplayName) {
      return;
    }
    _localDisplayName = trimmed;
    notifyListeners();
  }

  /// Updates the local cursor accent color.
  void setLocalCursorColor(Color color) {
    if (_localCursorColor.toARGB32() == color.toARGB32()) {
      return;
    }
    _localCursorColor = color;
  }

  // ---------------------------------------------------------------------------
  // Outbound local events
  // ---------------------------------------------------------------------------

  /// Broadcasts `stroke_start` when a local stroke begins.
  void notifyLocalStrokeStart(Stroke initialStroke) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    syncService.send(
      SyncMessage.strokeStart(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        stroke: initialStroke,
      ),
    );
  }

  /// Queues a local point into the throttled `stroke_points_delta` batcher.
  void notifyLocalStrokePoint(String strokeId, StrokePoint point) {
    if (_activeRoomCode == null) {
      return;
    }
    _deltaBatcher.addPoint(strokeId, point);
  }

  /// Flushes pending delta points and broadcasts `stroke_end`.
  void notifyLocalStrokeEnd(Stroke completedStroke) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      _deltaBatcher.discardStroke(completedStroke.id);
      return;
    }
    _deltaBatcher.flushStroke(completedStroke.id);
    syncService.send(
      SyncMessage.strokeEnd(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        strokeId: completedStroke.id,
        finalStroke: completedStroke,
      ),
    );
  }

  /// Discards buffered deltas and notifies remote peers to cancel a stroke.
  void notifyLocalStrokeCancelled(String strokeId) {
    _deltaBatcher.discardStroke(strokeId);
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    syncService.send(
      SyncMessage.strokeEnd(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        strokeId: strokeId,
        cancelled: true,
      ),
    );
  }

  /// Broadcasts a throttled `cursor_presence` update in scene coordinates.
  void notifyLocalCursor({
    required Offset scenePosition,
    required bool isDrawing,
    Color? color,
    bool force = false,
  }) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    final DateTime now = DateTime.now();
    if (!force &&
        _lastCursorSentAt != null &&
        now.difference(_lastCursorSentAt!) < cursorThrottleInterval) {
      return;
    }
    _lastCursorSentAt = now;

    syncService.send(
      SyncMessage.cursorPresence(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        cursor: CursorPresence(
          authorId: syncService.localAuthorId,
          displayName: _localDisplayName,
          color: color ?? _localCursorColor,
          x: scenePosition.dx,
          y: scenePosition.dy,
          isDrawing: isDrawing,
          isVisible: true,
          timestamp: now.microsecondsSinceEpoch,
        ),
      ),
    );
  }

  /// Broadcasts an `undo` operation scoped to [authorId].
  void notifyLocalUndo({required String authorId, String? strokeId}) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    syncService.send(
      SyncMessage.undo(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        authorId: authorId,
        strokeId: strokeId,
      ),
    );
  }

  /// Broadcasts a `redo` operation scoped to [authorId].
  void notifyLocalRedo({required String authorId, String? strokeId}) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    syncService.send(
      SyncMessage.redo(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        authorId: authorId,
        strokeId: strokeId,
      ),
    );
  }

  /// Broadcasts a `layer_update` message for create, delete, reorder, or edit.
  void notifyLocalLayerUpdate({
    required LayerUpdateAction action,
    DrawingLayer? layer,
    String? layerId,
    List<DrawingLayer>? layers,
  }) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    syncService.send(
      SyncMessage.layerUpdate(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        action: action,
        layer: layer,
        layerId: layerId,
        layers: layers,
      ),
    );
  }

  /// Sends a `full_state_sync` snapshot of all layers, timeline strokes, and
  /// hidden tombstones to connected peers.
  void broadcastFullState() {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null) {
      return;
    }
    syncService.send(
      SyncMessage.fullStateSync(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        layers: layerManager.layers,
        strokes: drawingController.history.timeline,
        hiddenStrokeIds: drawingController.history.hiddenStrokeIds,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Inbound remote events
  // ---------------------------------------------------------------------------

  String? get _activeRoomCode =>
      syncService.sessionInfo.isConnected ? syncService.sessionInfo.roomCode : null;

  void _sendPointsDelta(String strokeId, List<StrokePoint> points) {
    final String? roomCode = _activeRoomCode;
    if (roomCode == null || points.isEmpty) {
      return;
    }
    syncService.send(
      SyncMessage.strokePointsDelta(
        roomCode: roomCode,
        senderId: syncService.localAuthorId,
        strokeId: strokeId,
        points: points,
      ),
    );
  }

  void _handleSessionChanged(SyncSessionInfo info) {
    if (_disposed) {
      return;
    }
    if (info.connectionState == SyncConnectionState.disconnected) {
      _clearRemoteCursors();
      drawingController.clearRemoteActiveStrokes();
    }
    notifyListeners();
  }

  void _handleIncomingMessage(SyncMessage message) {
    if (_disposed || message.senderId == syncService.localAuthorId) {
      return;
    }

    switch (message.type) {
      case SyncMessageType.strokeStart:
        final Stroke? stroke = message.strokePayload;
        if (stroke != null) {
          drawingController.startRemoteStroke(stroke);
        }

      case SyncMessageType.strokePointsDelta:
        final String? strokeId = message.strokeIdPayload;
        final List<StrokePoint> points = message.deltaPointsPayload;
        if (strokeId != null && points.isNotEmpty) {
          drawingController.appendRemotePoints(strokeId, points);
        }

      case SyncMessageType.strokeEnd:
        final String? strokeId = message.strokeIdPayload;
        if (strokeId != null) {
          drawingController.endRemoteStroke(
            strokeId,
            finalStroke: message.strokePayload,
            cancelled: message.isCancelledPayload,
          );
        }

      case SyncMessageType.layerUpdate:
        _applyRemoteLayerMessage(message);

      case SyncMessageType.undo:
        final String? authorId = message.authorIdPayload;
        if (authorId != null) {
          drawingController.history.applyRemoteUndo(
            authorId: authorId,
            strokeId: message.strokeIdPayload,
          );
        }

      case SyncMessageType.redo:
        final String? authorId = message.authorIdPayload;
        if (authorId != null) {
          drawingController.history.applyRemoteRedo(
            authorId: authorId,
            strokeId: message.strokeIdPayload,
          );
        }

      case SyncMessageType.cursorPresence:
        final CursorPresence? cursor = message.cursorPayload;
        if (cursor != null) {
          _updateRemoteCursor(cursor);
        }

      case SyncMessageType.fullStateSync:
        final List<DrawingLayer> layers = message.layersPayload;
        if (layers.isNotEmpty) {
          layerManager.applyRemoteLayersSnapshot(layers);
        }
        drawingController.history.applyFullState(
          strokes: message.strokesPayload,
          hiddenStrokeIds: message.hiddenStrokeIdsPayload,
        );

      case SyncMessageType.roomPresence:
        if (message.requestFullSyncPayload) {
          broadcastFullState();
        }
        notifyListeners();
    }
  }

  void _applyRemoteLayerMessage(SyncMessage message) {
    final LayerUpdateAction? action = message.layerActionPayload;
    if (action == null) {
      return;
    }
    switch (action) {
      case LayerUpdateAction.create:
      case LayerUpdateAction.update:
        final DrawingLayer? layer = message.layerPayload;
        if (layer != null) {
          layerManager.applyRemoteLayerUpsert(layer);
        }
      case LayerUpdateAction.delete:
        final String? layerId = message.layerIdPayload;
        if (layerId != null) {
          layerManager.applyRemoteLayerDelete(layerId);
          drawingController.removeStrokesForLayer(layerId);
        }
      case LayerUpdateAction.reorder:
        final List<DrawingLayer> orderedLayers = message.layersPayload;
        if (orderedLayers.isNotEmpty) {
          layerManager.applyRemoteLayersSnapshot(orderedLayers);
        }
    }
  }

  void _updateRemoteCursor(CursorPresence cursor) {
    _cursorExpiryTimers[cursor.authorId]?.cancel();
    if (!cursor.isVisible) {
      _remoteCursors.remove(cursor.authorId);
      _cursorExpiryTimers.remove(cursor.authorId);
      notifyListeners();
      return;
    }

    _remoteCursors[cursor.authorId] = cursor;
    _cursorExpiryTimers[cursor.authorId] = Timer(cursorExpiryDuration, () {
      if (_disposed) {
        return;
      }
      _remoteCursors.remove(cursor.authorId);
      _cursorExpiryTimers.remove(cursor.authorId);
      notifyListeners();
    });
    notifyListeners();
  }

  void _clearRemoteCursors() {
    for (final Timer timer in _cursorExpiryTimers.values) {
      timer.cancel();
    }
    _cursorExpiryTimers.clear();
    _remoteCursors.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _deltaBatcher.dispose();
    _clearRemoteCursors();
    _sessionSub?.cancel();
    _messageSub?.cancel();
    super.dispose();
  }
}
