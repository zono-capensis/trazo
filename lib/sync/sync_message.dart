import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:ui' show Color, Offset;

import 'package:flutter/foundation.dart' show immutable;

import '../models/drawing_layer.dart';
import '../models/fill_operation.dart';
import '../models/stroke.dart';
import '../models/stroke_batch_operation.dart';
import '../models/stroke_point.dart';

/// Protocol message types exchanged between synced Trazo clients.
enum SyncMessageType {
  strokeStart('stroke_start'),
  strokePointsDelta('stroke_points_delta'),
  strokeEnd('stroke_end'),
  strokeBatch('stroke_batch'),
  fillOperation('fill_operation'),
  layerUpdate('layer_update'),
  undo('undo'),
  redo('redo'),
  cursorPresence('cursor_presence'),
  fullStateSync('full_state_sync'),
  roomPresence('room_presence');

  const SyncMessageType(this.wireValue);

  /// Canonical snake_case JSON string representation.
  final String wireValue;

  /// Serializes to wire string.
  String toJson() => wireValue;

  /// Parses [value] into a [SyncMessageType] or throws [FormatException].
  static SyncMessageType fromJson(String value) {
    for (final SyncMessageType type in SyncMessageType.values) {
      if (type.wireValue == value) {
        return type;
      }
    }
    throw FormatException('Unknown SyncMessageType: "$value"');
  }
}

/// Action kind carried inside a `layer_update` sync message.
enum LayerUpdateAction {
  create,
  delete,
  reorder,
  update;

  /// Serializes to JSON string.
  String toJson() => name;

  /// Parses [value] into [LayerUpdateAction] or throws [FormatException].
  static LayerUpdateAction fromJson(String value) {
    for (final LayerUpdateAction action in LayerUpdateAction.values) {
      if (action.name == value) {
        return action;
      }
    }
    throw FormatException('Unknown LayerUpdateAction: "$value"');
  }
}

/// Real-time cursor / stylus presence state for a remote participant.
@immutable
class CursorPresence {
  /// Creates an immutable [CursorPresence].
  const CursorPresence({
    required this.authorId,
    required this.displayName,
    required this.color,
    required this.x,
    required this.y,
    this.isDrawing = false,
    this.isVisible = true,
    required this.timestamp,
  });

  /// Deserializes a [CursorPresence] from JSON.
  factory CursorPresence.fromJson(Map<String, dynamic> json) {
    return CursorPresence(
      authorId: json['authorId'] as String,
      displayName: json['displayName'] as String,
      color: Color((json['color'] as num).toInt()),
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      isDrawing: (json['isDrawing'] as bool?) ?? false,
      isVisible: (json['isVisible'] as bool?) ?? true,
      timestamp: (json['timestamp'] as num).toInt(),
    );
  }

  /// Remote participant identifier.
  final String authorId;

  /// Short name rendered alongside the remote cursor.
  final String displayName;

  /// Accent color rendered on the remote cursor indicator.
  final Color color;

  /// Horizontal position in scene coordinates.
  final double x;

  /// Vertical position in scene coordinates.
  final double y;

  /// Whether the remote participant's stylus/pen is currently pressed down.
  final bool isDrawing;

  /// Whether the cursor should be displayed (`false` when inactive/left).
  final bool isVisible;

  /// Timestamp in microseconds since Unix epoch.
  final int timestamp;

  /// Scene-space offset of the cursor.
  Offset get offset => Offset(x, y);

  /// Serializes this [CursorPresence] to JSON.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'authorId': authorId,
      'displayName': displayName,
      'color': color.toARGB32(),
      'x': x,
      'y': y,
      'isDrawing': isDrawing,
      'isVisible': isVisible,
      'timestamp': timestamp,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is CursorPresence &&
        other.authorId == authorId &&
        other.displayName == displayName &&
        other.color == color &&
        other.x == x &&
        other.y == y &&
        other.isDrawing == isDrawing &&
        other.isVisible == isVisible &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(
    authorId,
    displayName,
    color,
    x,
    y,
    isDrawing,
    isVisible,
    timestamp,
  );
}

/// Envelope for all real-time synchronization messages exchanged in a room.
///
/// Fully JSON-serializable (`toJson`/`fromJson`, `toJsonString`/`fromJsonString`)
/// and decoupled from the underlying transport (WebSockets, loopback, etc.).
@immutable
class SyncMessage {
  /// Creates a raw [SyncMessage]. Prefer the typed factory constructors below.
  const SyncMessage({
    required this.type,
    required this.roomCode,
    required this.senderId,
    required this.timestamp,
    required this.payload,
  });

  /// Creates a `stroke_start` message carrying initial stroke metadata and points.
  factory SyncMessage.strokeStart({
    required String roomCode,
    required String senderId,
    required Stroke stroke,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.strokeStart,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{'stroke': stroke.toJson()},
    );
  }

  /// Creates a `stroke_points_delta` message carrying batched incremental points.
  factory SyncMessage.strokePointsDelta({
    required String roomCode,
    required String senderId,
    required String strokeId,
    required List<StrokePoint> points,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.strokePointsDelta,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'strokeId': strokeId,
        'points': points
            .map<Map<String, dynamic>>((StrokePoint p) => p.toJson())
            .toList(growable: false),
      },
    );
  }

  /// Creates a `stroke_end` message finalizing (or cancelling) an active stroke.
  factory SyncMessage.strokeEnd({
    required String roomCode,
    required String senderId,
    required String strokeId,
    Stroke? finalStroke,
    bool cancelled = false,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.strokeEnd,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'strokeId': strokeId,
        'cancelled': cancelled,
        if (finalStroke != null) 'stroke': finalStroke.toJson(),
      },
    );
  }

  /// Creates a `stroke_batch` message carrying a lasso transform, duplicate, or
  /// delete batch mutation.
  factory SyncMessage.strokeBatch({
    required String roomCode,
    required String senderId,
    required StrokeBatchOperation operation,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.strokeBatch,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{'batch': operation.toJson()},
    );
  }

  /// Creates a `fill_operation` message carrying a flood-fill seed & color.
  factory SyncMessage.fillOperation({
    required String roomCode,
    required String senderId,
    required FillOperation fill,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.fillOperation,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{'fill': fill.toJson()},
    );
  }

  /// Creates a `layer_update` message for layer create, delete, reorder, or
  /// property changes (opacity, visibility, lock, rename, template).
  factory SyncMessage.layerUpdate({
    required String roomCode,
    required String senderId,
    required LayerUpdateAction action,
    DrawingLayer? layer,
    String? layerId,
    List<DrawingLayer>? layers,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.layerUpdate,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'action': action.toJson(),
        if (layer != null) 'layer': layer.toJson(),
        'layerId': ?layerId,
        if (layers != null)
          'layers': layers
              .map<Map<String, dynamic>>((DrawingLayer l) => l.toJson())
              .toList(growable: false),
      },
    );
  }

  /// Creates an `undo` message scoped to [authorId].
  factory SyncMessage.undo({
    required String roomCode,
    required String senderId,
    required String authorId,
    String? strokeId,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.undo,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'authorId': authorId,
        'strokeId': ?strokeId,
      },
    );
  }

  /// Creates a `redo` message scoped to [authorId].
  factory SyncMessage.redo({
    required String roomCode,
    required String senderId,
    required String authorId,
    String? strokeId,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.redo,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'authorId': authorId,
        'strokeId': ?strokeId,
      },
    );
  }

  /// Creates a `cursor_presence` message broadcasting live pointer position.
  factory SyncMessage.cursorPresence({
    required String roomCode,
    required String senderId,
    required CursorPresence cursor,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.cursorPresence,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{'cursor': cursor.toJson()},
    );
  }

  /// Creates a `full_state_sync` snapshot used when a peer joins or reconnects.
  factory SyncMessage.fullStateSync({
    required String roomCode,
    required String senderId,
    required List<DrawingLayer> layers,
    required List<Stroke> strokes,
    Set<String> hiddenStrokeIds = const <String>{},
    List<FillOperation> fills = const <FillOperation>[],
    Set<String> hiddenFillIds = const <String>{},
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.fullStateSync,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'layers': layers
            .map<Map<String, dynamic>>((DrawingLayer l) => l.toJson())
            .toList(growable: false),
        'strokes': strokes
            .map<Map<String, dynamic>>((Stroke s) => s.toJson())
            .toList(growable: false),
        'hiddenStrokeIds': hiddenStrokeIds.toList(growable: false),
        'fills': fills
            .map<Map<String, dynamic>>((FillOperation f) => f.toJson())
            .toList(growable: false),
        'hiddenFillIds': hiddenFillIds.toList(growable: false),
      },
    );
  }

  /// Creates a `room_presence` control message indicating participant count.
  factory SyncMessage.roomPresence({
    required String roomCode,
    required String senderId,
    required int participantCount,
    bool requestFullSync = false,
    int? timestamp,
  }) {
    return SyncMessage(
      type: SyncMessageType.roomPresence,
      roomCode: roomCode,
      senderId: senderId,
      timestamp: timestamp ?? DateTime.now().microsecondsSinceEpoch,
      payload: <String, dynamic>{
        'participantCount': participantCount,
        'requestFullSync': requestFullSync,
      },
    );
  }

  /// Deserializes a [SyncMessage] from a JSON map.
  factory SyncMessage.fromJson(Map<String, dynamic> json) {
    return SyncMessage(
      type: SyncMessageType.fromJson(json['type'] as String),
      roomCode: json['roomCode'] as String,
      senderId: json['senderId'] as String,
      timestamp: (json['timestamp'] as num).toInt(),
      payload: Map<String, dynamic>.from(json['payload'] as Map),
    );
  }

  /// Deserializes a [SyncMessage] from an encoded JSON string.
  factory SyncMessage.fromJsonString(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('SyncMessage JSON root must be an object');
    }
    return SyncMessage.fromJson(Map<String, dynamic>.from(decoded));
  }

  /// Message type discriminator.
  final SyncMessageType type;

  /// Room code scoping this message.
  final String roomCode;

  /// Unique author/device identifier of the sender.
  final String senderId;

  /// Creation timestamp in microseconds since Unix epoch.
  final int timestamp;

  /// Typed JSON payload map for this message.
  final Map<String, dynamic> payload;

  /// Serializes this [SyncMessage] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'type': type.toJson(),
      'roomCode': roomCode,
      'senderId': senderId,
      'timestamp': timestamp,
      'payload': payload,
    };
  }

  /// Serializes this [SyncMessage] directly to a JSON wire string.
  String toJsonString() => jsonEncode(toJson());

  // ---------------------------------------------------------------------------
  // Typed payload decoders
  // ---------------------------------------------------------------------------

  /// Extracts the [Stroke] from `stroke_start` or `stroke_end` payloads.
  Stroke? get strokePayload {
    final Object? raw = payload['stroke'];
    if (raw is! Map) {
      return null;
    }
    return Stroke.fromJson(Map<String, dynamic>.from(raw));
  }

  /// Extracts `strokeId` from `stroke_points_delta`, `stroke_end`, `undo`, `redo`.
  String? get strokeIdPayload => payload['strokeId'] as String?;

  /// Extracts batched [StrokePoint]s from `stroke_points_delta`.
  List<StrokePoint> get deltaPointsPayload {
    final Object? raw = payload['points'];
    if (raw is! List) {
      return const <StrokePoint>[];
    }
    return raw
        .map<StrokePoint>(
          (dynamic item) =>
              StrokePoint.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);
  }

  /// Whether a `stroke_end` message represents a cancelled stroke.
  bool get isCancelledPayload => (payload['cancelled'] as bool?) ?? false;

  /// Extracts [LayerUpdateAction] from `layer_update`.
  LayerUpdateAction? get layerActionPayload {
    final Object? raw = payload['action'];
    if (raw is! String) {
      return null;
    }
    return LayerUpdateAction.fromJson(raw);
  }

  /// Extracts single [DrawingLayer] from `layer_update`.
  DrawingLayer? get layerPayload {
    final Object? raw = payload['layer'];
    if (raw is! Map) {
      return null;
    }
    return DrawingLayer.fromJson(Map<String, dynamic>.from(raw));
  }

  /// Extracts `layerId` from `layer_update`.
  String? get layerIdPayload => payload['layerId'] as String?;

  /// Extracts ordered [DrawingLayer] list from `layer_update` or `full_state_sync`.
  List<DrawingLayer> get layersPayload {
    final Object? raw = payload['layers'];
    if (raw is! List) {
      return const <DrawingLayer>[];
    }
    return raw
        .map<DrawingLayer>(
          (dynamic item) =>
              DrawingLayer.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);
  }

  /// Extracts [Stroke] list from `full_state_sync`.
  List<Stroke> get strokesPayload {
    final Object? raw = payload['strokes'];
    if (raw is! List) {
      return const <Stroke>[];
    }
    return raw
        .map<Stroke>(
          (dynamic item) =>
              Stroke.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);
  }

  /// Extracts hidden stroke tombstone IDs from `full_state_sync`.
  Set<String> get hiddenStrokeIdsPayload {
    final Object? raw = payload['hiddenStrokeIds'];
    if (raw is! List) {
      return const <String>{};
    }
    return raw.map<String>((dynamic item) => item as String).toSet();
  }

  /// Extracts [StrokeBatchOperation] from `stroke_batch` payloads.
  StrokeBatchOperation? get strokeBatchPayload {
    final Object? raw = payload['batch'];
    if (raw is! Map) {
      return null;
    }
    return StrokeBatchOperation.fromJson(Map<String, dynamic>.from(raw));
  }

  /// Extracts [FillOperation] from `fill_operation` payloads.
  FillOperation? get fillPayload {
    final Object? raw = payload['fill'];
    if (raw is! Map) {
      return null;
    }
    return FillOperation.fromJson(Map<String, dynamic>.from(raw));
  }

  /// Extracts [FillOperation] list from `full_state_sync`.
  List<FillOperation> get fillsPayload {
    final Object? raw = payload['fills'];
    if (raw is! List) {
      return const <FillOperation>[];
    }
    return raw
        .map<FillOperation>(
          (dynamic item) =>
              FillOperation.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);
  }

  /// Extracts hidden fill tombstone IDs from `full_state_sync`.
  Set<String> get hiddenFillIdsPayload {
    final Object? raw = payload['hiddenFillIds'];
    if (raw is! List) {
      return const <String>{};
    }
    return raw.map<String>((dynamic item) => item as String).toSet();
  }

  /// Extracts `authorId` from `undo` or `redo`.
  String? get authorIdPayload => payload['authorId'] as String?;

  /// Extracts [CursorPresence] from `cursor_presence`.
  CursorPresence? get cursorPayload {
    final Object? raw = payload['cursor'];
    if (raw is! Map) {
      return null;
    }
    return CursorPresence.fromJson(Map<String, dynamic>.from(raw));
  }

  /// Extracts participant count from `room_presence`.
  int get participantCountPayload =>
      (payload['participantCount'] as num?)?.toInt() ?? 1;

  /// Whether `room_presence` asks existing peers to send `full_state_sync`.
  bool get requestFullSyncPayload =>
      (payload['requestFullSync'] as bool?) ?? false;
}
