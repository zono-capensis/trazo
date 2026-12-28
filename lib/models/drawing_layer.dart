import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show immutable;

import 'canvas_template.dart';
import 'layer_blend_mode.dart';

/// An immutable canvas layer supporting visibility, locking, alpha lock,
/// blend mode, opacity, z-order, and optional template/reference metadata.
///
/// Fully JSON-serializable (`toJson`/`fromJson`) for future real-time sync.
@immutable
class DrawingLayer {
  /// Creates an immutable [DrawingLayer].
  const DrawingLayer({
    required this.id,
    required this.name,
    this.isVisible = true,
    this.isLocked = false,
    this.alphaLock = false,
    this.blendMode = LayerBlendMode.normal,
    this.opacity = 1.0,
    required this.order,
    this.isTemplateLayer = false,
    this.template,
    this.ownerId,
    this.isShared = true,
  }) : assert(opacity >= 0.0 && opacity <= 1.0),
       assert(order >= 0);

  /// Deserializes a [DrawingLayer] from a JSON map (backward-compatible with
  /// legacy documents missing `alphaLock`, `blendMode`, `ownerId`, or
  /// `isShared`).
  factory DrawingLayer.fromJson(Map<String, dynamic> json) {
    final Object? rawTemplate = json['template'];
    final Object? rawBlendMode = json['blendMode'];
    final Object? rawOwnerId = json['ownerId'];
    return DrawingLayer(
      id: json['id'] as String,
      name: json['name'] as String,
      isVisible: json['isVisible'] as bool,
      isLocked: json['isLocked'] as bool,
      alphaLock: (json['alphaLock'] as bool?) ?? false,
      blendMode: rawBlendMode is String
          ? LayerBlendMode.fromJson(rawBlendMode)
          : LayerBlendMode.normal,
      opacity: (json['opacity'] as num).toDouble().clamp(0.0, 1.0),
      order: (json['order'] as num).toInt(),
      isTemplateLayer: json['isTemplateLayer'] as bool,
      template: rawTemplate is Map
          ? CanvasTemplate.fromJson(Map<String, dynamic>.from(rawTemplate))
          : null,
      ownerId: rawOwnerId is String ? rawOwnerId : null,
      isShared: (json['isShared'] as bool?) ?? true,
    );
  }

  /// Stable identifier for the initial default drawing layer.
  static const String defaultLayerId = 'layer-default';

  /// Stable identifier for the procedural vector template layer.
  static const String vectorTemplateLayerId = 'layer-template-vector';

  static final Random _secureRandom = Random.secure();

  /// Generates a unique RFC 4122 version 4 UUID string for a layer.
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

  /// Unique layer identifier.
  final String id;

  /// Human-readable layer display name.
  final String name;

  /// Whether this layer is currently rendered on the canvas.
  final bool isVisible;

  /// Whether drawing and erasing are prevented on this layer.
  final bool isLocked;

  /// When `true`, new strokes on this layer only paint over pixels that already
  /// have non-zero alpha (`BlendMode.srcATop`).
  final bool alphaLock;

  /// Compositing blend mode for this layer (`normal`, `multiply`, `screen`,
  /// `overlay`, `add`).
  final LayerBlendMode blendMode;

  /// Layer compositing opacity in `[0.0, 1.0]`.
  final double opacity;

  /// Zero-based z-order index (`0` = bottom-most, higher renders on top).
  final int order;

  /// Whether this layer holds a vector template or reference image rather than
  /// regular freehand strokes.
  final bool isTemplateLayer;

  /// Optional serializable template configuration when [isTemplateLayer] is
  /// `true`.
  final CanvasTemplate? template;

  /// Optional owner `authorId` when this layer is personal (`null` = shared).
  final String? ownerId;

  /// Whether all participants in a collaborative room can edit this layer
  /// (`true` by default). When `false` and [ownerId] is non-null, only that
  /// author may draw, erase, fill, or transform strokes on this layer.
  final bool isShared;

  /// Whether this layer is restricted to a single owner ([ownerId]).
  bool get isPersonal => !isShared && ownerId != null;

  /// Whether strokes can currently be drawn or erased on this layer (ignoring
  /// author ownership).
  bool get canDraw => isVisible && !isLocked && !isTemplateLayer;

  /// Whether [authorId] is permitted to edit (draw, erase, fill, transform) on
  /// this layer.
  bool canBeEditedBy(String? authorId) {
    if (!canDraw) {
      return false;
    }
    if (isPersonal) {
      return authorId != null && authorId == ownerId;
    }
    return true;
  }

  /// Returns a copy of this layer with specified fields replaced.
  DrawingLayer copyWith({
    String? id,
    String? name,
    bool? isVisible,
    bool? isLocked,
    bool? alphaLock,
    LayerBlendMode? blendMode,
    double? opacity,
    int? order,
    bool? isTemplateLayer,
    CanvasTemplate? template,
    bool clearTemplate = false,
    String? ownerId,
    bool clearOwnerId = false,
    bool? isShared,
  }) {
    return DrawingLayer(
      id: id ?? this.id,
      name: name ?? this.name,
      isVisible: isVisible ?? this.isVisible,
      isLocked: isLocked ?? this.isLocked,
      alphaLock: alphaLock ?? this.alphaLock,
      blendMode: blendMode ?? this.blendMode,
      opacity: opacity ?? this.opacity,
      order: order ?? this.order,
      isTemplateLayer: isTemplateLayer ?? this.isTemplateLayer,
      template: clearTemplate ? null : (template ?? this.template),
      ownerId: clearOwnerId ? null : (ownerId ?? this.ownerId),
      isShared: isShared ?? this.isShared,
    );
  }

  /// Serializes this [DrawingLayer] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'isVisible': isVisible,
      'isLocked': isLocked,
      'alphaLock': alphaLock,
      'blendMode': blendMode.toJson(),
      'opacity': opacity,
      'order': order,
      'isTemplateLayer': isTemplateLayer,
      if (template != null) 'template': template!.toJson(),
      'ownerId': ?ownerId,
      'isShared': isShared,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is DrawingLayer &&
        other.id == id &&
        other.name == name &&
        other.isVisible == isVisible &&
        other.isLocked == isLocked &&
        other.alphaLock == alphaLock &&
        other.blendMode == blendMode &&
        other.opacity == opacity &&
        other.order == order &&
        other.isTemplateLayer == isTemplateLayer &&
        other.template == template &&
        other.ownerId == ownerId &&
        other.isShared == isShared;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    isVisible,
    isLocked,
    alphaLock,
    blendMode,
    opacity,
    order,
    isTemplateLayer,
    template,
    ownerId,
    isShared,
  );

  @override
  String toString() {
    return 'DrawingLayer(id: $id, name: $name, isVisible: $isVisible, '
        'isLocked: $isLocked, alphaLock: $alphaLock, '
        'blendMode: ${blendMode.name}, opacity: $opacity, order: $order, '
        'isTemplateLayer: $isTemplateLayer, template: $template, '
        'ownerId: $ownerId, isShared: $isShared)';
  }
}
