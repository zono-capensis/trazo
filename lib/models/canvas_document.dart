import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'drawing_layer.dart';
import 'fill_operation.dart';
import 'stroke.dart';

/// Lightweight index entry stored in `index.json` so the project gallery can
/// list saved canvases rapidly without loading all strokes into memory.
@immutable
class CanvasDocumentSummary {
  /// Creates a [CanvasDocumentSummary].
  const CanvasDocumentSummary({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.strokeCount,
    this.thumbnailPath,
  }) : assert(strokeCount >= 0);

  /// Deserializes a [CanvasDocumentSummary] from a JSON map.
  factory CanvasDocumentSummary.fromJson(Map<String, dynamic> json) {
    return CanvasDocumentSummary(
      id: json['id'] as String,
      title: json['title'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
      strokeCount: (json['strokeCount'] as num).toInt(),
      thumbnailPath: json['thumbnailPath'] as String?,
    );
  }

  /// Unique document identifier.
  final String id;

  /// Human-readable project title.
  final String title;

  /// Document creation timestamp (UTC).
  final DateTime createdAt;

  /// Last modification timestamp (UTC).
  final DateTime updatedAt;

  /// Total number of saved strokes in this canvas.
  final int strokeCount;

  /// Optional path to a cached thumbnail image (reserved for future modules).
  final String? thumbnailPath;

  /// Returns a copy with specified fields replaced.
  CanvasDocumentSummary copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? strokeCount,
    String? thumbnailPath,
    bool clearThumbnailPath = false,
  }) {
    return CanvasDocumentSummary(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      strokeCount: strokeCount ?? this.strokeCount,
      thumbnailPath: clearThumbnailPath
          ? null
          : (thumbnailPath ?? this.thumbnailPath),
    );
  }

  /// Serializes this summary to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'strokeCount': strokeCount,
      'thumbnailPath': ?thumbnailPath,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is CanvasDocumentSummary &&
        other.id == id &&
        other.title == title &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.strokeCount == strokeCount &&
        other.thumbnailPath == thumbnailPath;
  }

  @override
  int get hashCode =>
      Object.hash(id, title, createdAt, updatedAt, strokeCount, thumbnailPath);

  @override
  String toString() {
    return 'CanvasDocumentSummary(id: $id, title: $title, '
        'strokeCount: $strokeCount, updatedAt: $updatedAt)';
  }
}

/// Complete, immutable, JSON-serializable Trazo drawing project containing
/// metadata, ordered [DrawingLayer]s, and [Stroke]s.
@immutable
class CanvasDocument {
  /// Creates an immutable [CanvasDocument].
  CanvasDocument({
    required this.id,
    required this.title,
    required DateTime createdAt,
    required DateTime updatedAt,
    required List<DrawingLayer> layers,
    required List<Stroke> strokes,
    List<FillOperation> fills = const <FillOperation>[],
    this.thumbnailPath,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc(),
       layers = List<DrawingLayer>.unmodifiable(layers),
       strokes = List<Stroke>.unmodifiable(strokes),
       fills = List<FillOperation>.unmodifiable(fills);

  /// Creates a new empty [CanvasDocument] with a single default drawing layer.
  factory CanvasDocument.createEmpty({
    String? id,
    String title = 'Sin título',
    DateTime? now,
  }) {
    final DateTime timestamp = (now ?? DateTime.now()).toUtc();
    return CanvasDocument(
      id: id ?? generateId(),
      title: title,
      createdAt: timestamp,
      updatedAt: timestamp,
      layers: const <DrawingLayer>[
        DrawingLayer(
          id: DrawingLayer.defaultLayerId,
          name: 'Capa 1',
          isVisible: true,
          isLocked: false,
          opacity: 1.0,
          order: 0,
          isTemplateLayer: false,
        ),
      ],
      strokes: const <Stroke>[],
    );
  }

  /// Deserializes a [CanvasDocument] from a JSON map.
  factory CanvasDocument.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawLayers = json['layers'] as List<dynamic>;
    final List<dynamic> rawStrokes = json['strokes'] as List<dynamic>;
    final Object? rawFills = json['fills'];

    return CanvasDocument(
      id: json['id'] as String,
      title: json['title'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      layers: rawLayers
          .map<DrawingLayer>(
            (dynamic item) =>
                DrawingLayer.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList(growable: false),
      strokes: rawStrokes
          .map<Stroke>(
            (dynamic item) =>
                Stroke.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList(growable: false),
      fills: rawFills is List
          ? rawFills
                .map<FillOperation>(
                  (dynamic item) => FillOperation.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ),
                )
                .toList(growable: false)
          : const <FillOperation>[],
      thumbnailPath: json['thumbnailPath'] as String?,
    );
  }

  /// Deserializes a [CanvasDocument] from an encoded JSON string.
  factory CanvasDocument.fromJsonString(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('CanvasDocument JSON root must be an object');
    }
    return CanvasDocument.fromJson(Map<String, dynamic>.from(decoded));
  }

  static final Random _secureRandom = Random.secure();

  /// Generates a unique RFC 4122 version 4 UUID string for a document.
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

  /// Unique identifier of this document.
  final String id;

  /// Human-readable title displayed in the gallery.
  final String title;

  /// Creation timestamp (UTC).
  final DateTime createdAt;

  /// Last modified timestamp (UTC).
  final DateTime updatedAt;

  /// Ordered list of layers in this canvas.
  final List<DrawingLayer> layers;

  /// Ordered list of committed visible strokes in this canvas.
  final List<Stroke> strokes;

  /// Ordered list of committed flood-fill operations in this canvas.
  final List<FillOperation> fills;

  /// Optional filesystem path to a thumbnail preview.
  final String? thumbnailPath;

  /// Builds the lightweight [CanvasDocumentSummary] for the project index.
  CanvasDocumentSummary toSummary() {
    return CanvasDocumentSummary(
      id: id,
      title: title,
      createdAt: createdAt,
      updatedAt: updatedAt,
      strokeCount: strokes.length,
      thumbnailPath: thumbnailPath,
    );
  }

  /// Returns a copy of this document with specified fields replaced.
  CanvasDocument copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<DrawingLayer>? layers,
    List<Stroke>? strokes,
    List<FillOperation>? fills,
    String? thumbnailPath,
    bool clearThumbnailPath = false,
  }) {
    return CanvasDocument(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      layers: layers ?? this.layers,
      strokes: strokes ?? this.strokes,
      fills: fills ?? this.fills,
      thumbnailPath: clearThumbnailPath
          ? null
          : (thumbnailPath ?? this.thumbnailPath),
    );
  }

  /// Serializes this [CanvasDocument] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'layers': layers
          .map<Map<String, dynamic>>((DrawingLayer l) => l.toJson())
          .toList(growable: false),
      'strokes': strokes
          .map<Map<String, dynamic>>((Stroke s) => s.toJson())
          .toList(growable: false),
      'fills': fills
          .map<Map<String, dynamic>>((FillOperation f) => f.toJson())
          .toList(growable: false),
      'thumbnailPath': ?thumbnailPath,
    };
  }

  /// Serializes this [CanvasDocument] to a JSON string.
  String toJsonString() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is CanvasDocument &&
        other.id == id &&
        other.title == title &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        listEquals<DrawingLayer>(other.layers, layers) &&
        listEquals<Stroke>(other.strokes, strokes) &&
        listEquals<FillOperation>(other.fills, fills) &&
        other.thumbnailPath == thumbnailPath;
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    createdAt,
    updatedAt,
    Object.hashAll(layers),
    Object.hashAll(strokes),
    Object.hashAll(fills),
    thumbnailPath,
  );

  @override
  String toString() {
    return 'CanvasDocument(id: $id, title: $title, layers: ${layers.length}, '
        'strokes: ${strokes.length}, updatedAt: $updatedAt)';
  }
}
