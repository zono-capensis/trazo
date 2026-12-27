import 'dart:math' show Random;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'brush_type.dart';
import 'drawing_layer.dart';
import 'stroke_point.dart';

/// An immutable drawing or eraser stroke composed of ordered [StrokePoint]s.
///
/// Designed for strict typing and full JSON round-trip serialization so strokes
/// can later be replicated over WebSockets or merged via CRDTs.
@immutable
class Stroke {
  /// Creates an immutable [Stroke].
  ///
  /// The [points] list is copied into an unmodifiable list to preserve
  /// immutability across rendering and future sync operations.
  ///
  /// If [brushType] is omitted, it defaults to [BrushType.eraser] when
  /// [isEraser] is `true`, and [BrushType.pen] otherwise. Conversely, if
  /// [isEraser] is omitted, it is derived from `brushType == BrushType.eraser`.
  Stroke({
    required this.id,
    required this.authorId,
    this.layerId = DrawingLayer.defaultLayerId,
    required List<StrokePoint> points,
    required this.color,
    required this.baseWidth,
    BrushType? brushType,
    bool? isEraser,
    this.opacity = 1.0,
    this.clipToAlpha = false,
    required this.timestamp,
  }) : assert(baseWidth > 0.0),
       assert(opacity >= 0.0 && opacity <= 1.0),
       brushType =
           brushType ?? ((isEraser ?? false) ? BrushType.eraser : BrushType.pen),
       isEraser = isEraser ?? (brushType == BrushType.eraser),
       points = List<StrokePoint>.unmodifiable(points);

  /// Deserializes a [Stroke] from a JSON map.
  ///
  /// Remains backward-compatible with earlier payloads that do not include
  /// `brushType`, `opacity`, or `layerId`.
  factory Stroke.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawPoints = json['points'] as List<dynamic>;
    final List<StrokePoint> parsedPoints = rawPoints
        .map<StrokePoint>(
          (dynamic item) =>
              StrokePoint.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);

    final bool? rawIsEraser = json['isEraser'] as bool?;
    final String? rawBrushType = json['brushType'] as String?;
    final BrushType resolvedBrushType = rawBrushType != null
        ? BrushType.fromJson(rawBrushType)
        : ((rawIsEraser ?? false) ? BrushType.eraser : BrushType.pen);
    final bool resolvedIsEraser =
        rawIsEraser ?? (resolvedBrushType == BrushType.eraser);
    final double resolvedOpacity = json['opacity'] != null
        ? (json['opacity'] as num).toDouble().clamp(0.0, 1.0)
        : 1.0;
    final String resolvedLayerId =
        (json['layerId'] as String?) ?? DrawingLayer.defaultLayerId;

    return Stroke(
      id: json['id'] as String,
      authorId: json['authorId'] as String,
      layerId: resolvedLayerId,
      points: parsedPoints,
      color: Color((json['color'] as num).toInt()),
      baseWidth: (json['baseWidth'] as num).toDouble(),
      brushType: resolvedBrushType,
      isEraser: resolvedIsEraser,
      opacity: resolvedOpacity,
      clipToAlpha: (json['clipToAlpha'] as bool?) ?? false,
      timestamp: (json['timestamp'] as num).toInt(),
    );
  }

  static final Random _secureRandom = Random.secure();

  /// Deterministic total ordering for conflict-free merging of concurrent
  /// strokes across devices:
  /// 1. `timestamp` (ascending)
  /// 2. `authorId` (lexicographical tie-breaker)
  /// 3. `id` (lexicographical final tie-breaker)
  static int compareDeterministic(Stroke a, Stroke b) {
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

  /// Generates a globally unique RFC 4122 version 4 UUID string for a stroke.
  static String generateId() {
    final List<int> bytes = List<int>.generate(
      16,
      (_) => _secureRandom.nextInt(256),
      growable: false,
    );
    // Set version 4 (0100xxxx) and RFC 4122 variant (10xxxxxx).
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

  /// Unique identifier of this stroke (UUID v4 by default).
  final String id;

  /// Identifier of the user/device that created this stroke.
  final String authorId;

  /// Identifier of the [DrawingLayer] that owns this stroke.
  final String layerId;

  /// Ordered, unmodifiable list of sampled points forming the stroke.
  final List<StrokePoint> points;

  /// Base ink color of the stroke.
  final Color color;

  /// Nominal stroke width in logical pixels at standard pressure.
  final double baseWidth;

  /// Brush tool used to render this stroke (`pen`, `pencil`, `marker`, `eraser`).
  final BrushType brushType;

  /// Whether this stroke acts as an eraser instead of ink.
  final bool isEraser;

  /// Stroke opacity in the range `[0.0, 1.0]`.
  final double opacity;

  /// When `true`, this stroke was drawn while the target layer had `alphaLock`
  /// active and paints only over existing opaque pixels (`BlendMode.srcATop`).
  final bool clipToAlpha;

  /// Stroke creation timestamp in microseconds since Unix epoch.
  final int timestamp;

  /// Returns a new [Stroke] with [point] appended to [points].
  Stroke withPoint(StrokePoint point) {
    return copyWith(points: <StrokePoint>[...points, point]);
  }

  /// Returns a copy of this stroke with the specified fields replaced.
  Stroke copyWith({
    String? id,
    String? authorId,
    String? layerId,
    List<StrokePoint>? points,
    Color? color,
    double? baseWidth,
    BrushType? brushType,
    bool? isEraser,
    double? opacity,
    bool? clipToAlpha,
    int? timestamp,
  }) {
    final BrushType nextBrushType = brushType ?? this.brushType;
    final bool nextIsEraser =
        isEraser ??
        (brushType != null ? brushType == BrushType.eraser : this.isEraser);
    return Stroke(
      id: id ?? this.id,
      authorId: authorId ?? this.authorId,
      layerId: layerId ?? this.layerId,
      points: points ?? this.points,
      color: color ?? this.color,
      baseWidth: baseWidth ?? this.baseWidth,
      brushType: nextBrushType,
      isEraser: nextIsEraser,
      opacity: opacity ?? this.opacity,
      clipToAlpha: clipToAlpha ?? this.clipToAlpha,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  /// Serializes this [Stroke] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'authorId': authorId,
      'layerId': layerId,
      'points': points
          .map<Map<String, dynamic>>((StrokePoint point) => point.toJson())
          .toList(growable: false),
      'color': color.toARGB32(),
      'baseWidth': baseWidth,
      'brushType': brushType.toJson(),
      'isEraser': isEraser,
      'opacity': opacity,
      'clipToAlpha': clipToAlpha,
      'timestamp': timestamp,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is Stroke &&
        other.id == id &&
        other.authorId == authorId &&
        other.layerId == layerId &&
        listEquals<StrokePoint>(other.points, points) &&
        other.color == color &&
        other.baseWidth == baseWidth &&
        other.brushType == brushType &&
        other.isEraser == isEraser &&
        other.opacity == opacity &&
        other.clipToAlpha == clipToAlpha &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(
    id,
    authorId,
    layerId,
    Object.hashAll(points),
    color,
    baseWidth,
    brushType,
    isEraser,
    opacity,
    clipToAlpha,
    timestamp,
  );

  @override
  String toString() {
    return 'Stroke(id: $id, authorId: $authorId, layerId: $layerId, '
        'points: ${points.length}, '
        'color: ${color.toARGB32().toRadixString(16)}, '
        'baseWidth: $baseWidth, brushType: ${brushType.name}, '
        'isEraser: $isEraser, opacity: $opacity, timestamp: $timestamp)';
  }
}
