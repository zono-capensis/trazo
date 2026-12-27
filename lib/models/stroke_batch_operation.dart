import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'stroke.dart';
import 'stroke_transform.dart';

/// Kind of selection batch operation recorded in history and synced across
/// tablets.
enum StrokeBatchKind {
  /// In-place geometric transform (translate / scale / rotate) of strokes.
  transform,

  /// Duplication of selected strokes into new strokes with unique IDs.
  duplicate,

  /// Deletion of selected strokes (reversible via per-author undo).
  delete;

  /// Serializes to lowercase JSON string.
  String toJson() => name;

  /// Deserializes from JSON string or throws [FormatException].
  static StrokeBatchKind fromJson(String value) {
    for (final StrokeBatchKind kind in StrokeBatchKind.values) {
      if (kind.name == value) {
        return kind;
      }
    }
    throw FormatException('Unknown StrokeBatchKind value: "$value"');
  }
}

/// Immutable, JSON-serializable batch mutation applied to one or more [Stroke]s
/// from the Lasso / Transform tool.
///
/// Stores both [beforeStrokes] and [afterStrokes] so `DrawingHistory` can
/// cleanly apply, undo, and redo transforms, duplications, and deletions per
/// `authorId` while keeping all committed [Stroke] points as real geometry.
@immutable
class StrokeBatchOperation {
  /// Creates an immutable [StrokeBatchOperation].
  StrokeBatchOperation({
    required this.id,
    required this.authorId,
    required this.kind,
    List<Stroke> beforeStrokes = const <Stroke>[],
    List<Stroke> afterStrokes = const <Stroke>[],
    this.transform,
    required this.timestamp,
  }) : beforeStrokes = List<Stroke>.unmodifiable(beforeStrokes),
       afterStrokes = List<Stroke>.unmodifiable(afterStrokes);

  /// Deserializes a [StrokeBatchOperation] from a JSON map.
  factory StrokeBatchOperation.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawBefore =
        (json['beforeStrokes'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> rawAfter =
        (json['afterStrokes'] as List<dynamic>?) ?? const <dynamic>[];
    final Object? rawTransform = json['transform'];
    return StrokeBatchOperation(
      id: json['id'] as String,
      authorId: json['authorId'] as String,
      kind: StrokeBatchKind.fromJson(json['kind'] as String),
      beforeStrokes: rawBefore
          .map<Stroke>(
            (dynamic item) =>
                Stroke.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList(growable: false),
      afterStrokes: rawAfter
          .map<Stroke>(
            (dynamic item) =>
                Stroke.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList(growable: false),
      transform: rawTransform is Map
          ? StrokeTransform.fromJson(Map<String, dynamic>.from(rawTransform))
          : null,
      timestamp: (json['timestamp'] as num).toInt(),
    );
  }

  static final Random _secureRandom = Random.secure();

  /// Generates a unique RFC 4122 version 4 UUID string for a batch operation.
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

  /// Unique operation identifier (used as undo/redo & sync idempotency key).
  final String id;

  /// Author who performed this batch action (for per-author undo/redo).
  final String authorId;

  /// Mutation kind (`transform`, `duplicate`, or `delete`).
  final StrokeBatchKind kind;

  /// Original strokes prior to mutation (used on `undo` for transform/delete).
  final List<Stroke> beforeStrokes;

  /// Resulting strokes after mutation (used on apply/`redo` for transform/duplicate).
  final List<Stroke> afterStrokes;

  /// Optional affine transform parameters associated with this batch.
  final StrokeTransform? transform;

  /// Timestamp in microseconds since Unix epoch.
  final int timestamp;

  /// Serializes this [StrokeBatchOperation] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'authorId': authorId,
      'kind': kind.toJson(),
      'beforeStrokes': beforeStrokes
          .map<Map<String, dynamic>>((Stroke s) => s.toJson())
          .toList(growable: false),
      'afterStrokes': afterStrokes
          .map<Map<String, dynamic>>((Stroke s) => s.toJson())
          .toList(growable: false),
      if (transform != null) 'transform': transform!.toJson(),
      'timestamp': timestamp,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is StrokeBatchOperation &&
        other.id == id &&
        other.authorId == authorId &&
        other.kind == kind &&
        listEquals(other.beforeStrokes, beforeStrokes) &&
        listEquals(other.afterStrokes, afterStrokes) &&
        other.transform == transform &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(
    id,
    authorId,
    kind,
    Object.hashAll(beforeStrokes),
    Object.hashAll(afterStrokes),
    transform,
    timestamp,
  );
}
