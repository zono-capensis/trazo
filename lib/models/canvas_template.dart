import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable;

/// Available procedural vector templates and reference image template mode.
///
/// Serialized as lowercase/camelCase enum names for compact JSON payloads.
enum CanvasTemplateType {
  /// Plain blank canvas with no guide overlay.
  blank,

  /// Standard Cartesian square grid.
  grid,

  /// Minimal dot-grid guide.
  dotGrid,

  /// Calligraphy / ruled handwriting lines with ascender, x-height, baseline,
  /// descender, and subtle slant guides.
  calligraphy,

  /// True 30° / 150° / vertical isometric grid.
  isometric,

  /// One-point perspective horizon and radial vanishing guidelines.
  perspective,

  /// Imported local gallery image used as a reference/tracing layer.
  referenceImage;

  /// Vector templates selectable from the template library grid.
  static const List<CanvasTemplateType> vectorTemplates = <CanvasTemplateType>[
    CanvasTemplateType.blank,
    CanvasTemplateType.grid,
    CanvasTemplateType.dotGrid,
    CanvasTemplateType.calligraphy,
    CanvasTemplateType.isometric,
    CanvasTemplateType.perspective,
  ];

  /// Serializes this [CanvasTemplateType] to a JSON string.
  String toJson() => name;

  /// Deserializes a [CanvasTemplateType] from its JSON string name.
  static CanvasTemplateType fromJson(String value) {
    for (final CanvasTemplateType type in CanvasTemplateType.values) {
      if (type.name == value) {
        return type;
      }
    }
    throw FormatException('Unknown CanvasTemplateType value: "$value"');
  }

  /// Human-readable Spanish label for UI display.
  String get label {
    return switch (this) {
      CanvasTemplateType.blank => 'Hoja blanca',
      CanvasTemplateType.grid => 'Cuadrícula',
      CanvasTemplateType.dotGrid => 'Puntos',
      CanvasTemplateType.calligraphy => 'Caligrafía',
      CanvasTemplateType.isometric => 'Isométrica',
      CanvasTemplateType.perspective => 'Perspectiva',
      CanvasTemplateType.referenceImage => 'Imagen de referencia',
    };
  }
}

/// Serializable descriptor for a vector template or local reference image
/// attached to a template [DrawingLayer].
@immutable
class CanvasTemplate {
  /// Creates an immutable [CanvasTemplate].
  const CanvasTemplate({
    required this.type,
    this.imagePath,
    this.spacing = 32.0,
    this.lineColor = const Color(0xFF94A3B8),
  }) : assert(spacing > 4.0);

  /// Convenience constructor for a procedural vector guide template.
  const CanvasTemplate.vector(
    this.type, {
    this.spacing = 32.0,
    this.lineColor = const Color(0xFF94A3B8),
  }) : imagePath = null,
       assert(type != CanvasTemplateType.referenceImage),
       assert(spacing > 4.0);

  /// Convenience constructor for an imported local reference image template.
  const CanvasTemplate.referenceImage({
    required String this.imagePath,
  }) : type = CanvasTemplateType.referenceImage,
       spacing = 32.0,
       lineColor = const Color(0xFF94A3B8);

  /// Deserializes a [CanvasTemplate] from a JSON map.
  factory CanvasTemplate.fromJson(Map<String, dynamic> json) {
    return CanvasTemplate(
      type: CanvasTemplateType.fromJson(json['type'] as String),
      imagePath: json['imagePath'] as String?,
      spacing: json['spacing'] != null
          ? (json['spacing'] as num).toDouble()
          : 32.0,
      lineColor: json['lineColor'] != null
          ? Color((json['lineColor'] as num).toInt())
          : const Color(0xFF94A3B8),
    );
  }

  /// Kind of template represented by this descriptor.
  final CanvasTemplateType type;

  /// Local filesystem path for [CanvasTemplateType.referenceImage] templates.
  final String? imagePath;

  /// Base guide spacing in logical canvas pixels for procedural templates.
  final double spacing;

  /// Guide stroke/dot color for procedural templates.
  final Color lineColor;

  /// Whether this template represents an imported reference image.
  bool get isReferenceImage => type == CanvasTemplateType.referenceImage;

  /// Returns a copy with specified fields replaced.
  CanvasTemplate copyWith({
    CanvasTemplateType? type,
    String? imagePath,
    bool clearImagePath = false,
    double? spacing,
    Color? lineColor,
  }) {
    return CanvasTemplate(
      type: type ?? this.type,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      spacing: spacing ?? this.spacing,
      lineColor: lineColor ?? this.lineColor,
    );
  }

  /// Serializes this [CanvasTemplate] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'type': type.toJson(),
      'imagePath': imagePath,
      'spacing': spacing,
      'lineColor': lineColor.toARGB32(),
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is CanvasTemplate &&
        other.type == type &&
        other.imagePath == imagePath &&
        other.spacing == spacing &&
        other.lineColor == lineColor;
  }

  @override
  int get hashCode => Object.hash(type, imagePath, spacing, lineColor);

  @override
  String toString() {
    return 'CanvasTemplate(type: ${type.name}, imagePath: $imagePath, '
        'spacing: $spacing)';
  }
}
