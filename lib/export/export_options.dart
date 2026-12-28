import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable;

/// Supported output formats for canvas export (raster PNG/JPG and vector SVG).
enum ExportFormat {
  png(extension: 'png', mimeType: 'image/png', label: 'PNG'),
  jpg(extension: 'jpg', mimeType: 'image/jpeg', label: 'JPG'),
  svg(extension: 'svg', mimeType: 'image/svg+xml', label: 'SVG');

  const ExportFormat({
    required this.extension,
    required this.mimeType,
    required this.label,
  });

  /// File extension without leading dot.
  final String extension;

  /// Standard MIME type for native OS sharing.
  final String mimeType;

  /// Human-readable UI label.
  final String label;

  /// Whether this format supports an alpha (transparency) channel.
  bool get supportsTransparency => this != ExportFormat.jpg;

  /// Whether this format is resolution-independent vector output.
  bool get isVector => this == ExportFormat.svg;
}

/// Which layers are included in an export.
enum ExportLayerScope {
  /// Export all currently visible layers in z-order.
  allVisible('Todas las visibles'),

  /// Export only the currently active layer.
  activeLayerOnly('Solo capa activa');

  const ExportLayerScope(this.label);

  /// Human-readable Spanish label.
  final String label;
}

/// Resolution scale multipliers supported in the export dialog.
enum ExportScale {
  x1(factor: 1.0, label: '1x'),
  x2(factor: 2.0, label: '2x');

  const ExportScale({required this.factor, required this.label});

  /// Pixel density multiplier relative to logical canvas dimensions.
  final double factor;

  /// Human-readable UI label.
  final String label;
}

/// Immutable configuration passed to `CanvasExporter`.
@immutable
class ExportOptions {
  /// Creates an [ExportOptions].
  const ExportOptions({
    this.format = ExportFormat.png,
    this.scale = ExportScale.x1,
    this.layerScope = ExportLayerScope.allVisible,
    this.includeBackground = true,
    this.includeTemplates = true,
    this.backgroundColor = const Color(0xFFFAFAFA),
    this.jpgQuality = 92,
  }) : assert(jpgQuality >= 1 && jpgQuality <= 100);

  /// Target file format (`PNG`, `JPG`, or `SVG`).
  final ExportFormat format;

  /// Output resolution scale (`1x` or `2x`, ignored for vector SVG).
  final ExportScale scale;

  /// Whether to export all visible layers or only the currently active layer.
  final ExportLayerScope layerScope;

  /// Whether to paint [backgroundColor] behind the strokes.
  ///
  /// When [format] is [ExportFormat.jpg], background fill is always applied
  /// because JPEG does not support alpha transparency.
  final bool includeBackground;

  /// Whether visible template/reference layers are rendered in the export.
  final bool includeTemplates;

  /// Solid background color painted when [effectiveIncludeBackground] is true.
  final Color backgroundColor;

  /// JPEG compression quality (`1..100`).
  final int jpgQuality;

  /// Effective background flag taking JPEG opacity requirements into account.
  bool get effectiveIncludeBackground =>
      includeBackground || !format.supportsTransparency;

  /// Returns a copy with updated fields.
  ExportOptions copyWith({
    ExportFormat? format,
    ExportScale? scale,
    ExportLayerScope? layerScope,
    bool? includeBackground,
    bool? includeTemplates,
    Color? backgroundColor,
    int? jpgQuality,
  }) {
    return ExportOptions(
      format: format ?? this.format,
      scale: scale ?? this.scale,
      layerScope: layerScope ?? this.layerScope,
      includeBackground: includeBackground ?? this.includeBackground,
      includeTemplates: includeTemplates ?? this.includeTemplates,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      jpgQuality: jpgQuality ?? this.jpgQuality,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ExportOptions &&
        other.format == format &&
        other.scale == scale &&
        other.layerScope == layerScope &&
        other.includeBackground == includeBackground &&
        other.includeTemplates == includeTemplates &&
        other.backgroundColor == backgroundColor &&
        other.jpgQuality == jpgQuality;
  }

  @override
  int get hashCode => Object.hash(
    format,
    scale,
    layerScope,
    includeBackground,
    includeTemplates,
    backgroundColor,
    jpgQuality,
  );
}
