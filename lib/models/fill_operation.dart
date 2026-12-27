import 'dart:math' show Random;
import 'dart:ui' show Color, Offset;

import 'package:flutter/foundation.dart' show immutable;

import 'drawing_layer.dart';

/// Immutable, JSON-serializable flood-fill operation recorded in canvas history
/// and replicated in real time between paired tablets.
@immutable
class FillOperation {
  /// Creates an immutable [FillOperation].
  const FillOperation({
    required this.id,
    this.layerId = DrawingLayer.defaultLayerId,
    required this.authorId,
    required this.x,
    required this.y,
    required this.color,
    this.tolerance = 0.18,
    this.opacity = 1.0,
    required this.timestamp,
  }) : assert(tolerance >= 0.0 && tolerance <= 1.0),
       assert(opacity >= 0.0 && opacity <= 1.0);

  /// Deserializes a [FillOperation] from a JSON map.
  factory FillOperation.fromJson(Map<String, dynamic> json) {
    return FillOperation(
      id: json['id'] as String,
      layerId: (json['layerId'] as String?) ?? DrawingLayer.defaultLayerId,
      authorId: json['authorId'] as String,
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      color: Color((json['color'] as num).toInt()),
      tolerance: json['tolerance'] != null
          ? (json['tolerance'] as num).toDouble().clamp(0.0, 1.0)
          : 0.18,
      opacity: json['opacity'] != null
          ? (json['opacity'] as num).toDouble().clamp(0.0, 1.0)
          : 1.0,
      timestamp: (json['timestamp'] as num).toInt(),
    );
  }

  static final Random _secureRandom = Random.secure();

  /// Generates a unique RFC 4122 version 4 UUID string for a fill operation.
  static String generateId() {
    final List<int> bytes = List<int>.generate(
      16,
      (_) => _secureRandom.nextInt(256),
      growable: false,
    );
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    String hex(int start, int end) {
      final StringBuffer buffer = StringBuffer();
      for (int i = start; i < end; i++) {
        buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
      }
      return buffer.toString();
    }

    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  /// Deterministic ordering for merging concurrent fill operations across devices.
  static int compareDeterministic(FillOperation a, FillOperation b) {
    final int timeCmp = a.timestamp.compareTo(b.timestamp);
    if (timeCmp != 0) {
      return timeCmp;
    }
    final int authorCmp = a.authorId.compareTo(b.authorId);
    if (authorCmp != 0) {
      return authorCmp;
    }
    return a.id.compareTo(b.id);
  }

  /// Unique operation identifier.
  final String id;

  /// Target [DrawingLayer] identifier receiving the fill.
  final String layerId;

  /// Author identifier for per-author undo/redo isolation.
  final String authorId;

  /// Seed horizontal coordinate in logical scene space.
  final double x;

  /// Seed vertical coordinate in logical scene space.
  final double y;

  /// Target fill color.
  final Color color;

  /// Color matching tolerance in `[0.0, 1.0]`.
  final double tolerance;

  /// Fill opacity in `[0.0, 1.0]`.
  final double opacity;

  /// Creation timestamp in microseconds since Unix epoch.
  final int timestamp;

  /// Seed position as a Flutter [Offset].
  Offset get offset => Offset(x, y);

  /// Returns a copy with specified fields replaced.
  FillOperation copyWith({
    String? id,
    String? layerId,
    String? authorId,
    double? x,
    double? y,
    Color? color,
    double? tolerance,
    double? opacity,
    int? timestamp,
  }) {
    return FillOperation(
      id: id ?? this.id,
      layerId: layerId ?? this.layerId,
      authorId: authorId ?? this.authorId,
      x: x ?? this.x,
      y: y ?? this.y,
      color: color ?? this.color,
      tolerance: tolerance ?? this.tolerance,
      opacity: opacity ?? this.opacity,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  /// Serializes this [FillOperation] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'layerId': layerId,
      'authorId': authorId,
      'x': x,
      'y': y,
      'color': color.toARGB32(),
      'tolerance': tolerance,
      'opacity': opacity,
      'timestamp': timestamp,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is FillOperation &&
        other.id == id &&
        other.layerId == layerId &&
        other.authorId == authorId &&
        other.x == x &&
        other.y == y &&
        other.color == color &&
        other.tolerance == tolerance &&
        other.opacity == opacity &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(
    id,
    layerId,
    authorId,
    x,
    y,
    color,
    tolerance,
    opacity,
    timestamp,
  );

  @override
  String toString() {
    return 'FillOperation(id: $id, layerId: $layerId, authorId: $authorId, '
        'x: $x, y: $y, tolerance: $tolerance, timestamp: $timestamp)';
  }
}
