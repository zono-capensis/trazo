import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable;

/// Supported raster image output formats for canvas export.
enum ExportFormat {
  png(extension: 'png', mimeType: 'image/png', label: 'PNG'),
  jpg(extension: 'jpg', mimeType: 'image/jpeg', label: 'JPG');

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
  bool get supportsTransparency => this == ExportFormat.png;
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
    this.includeBackground = true,
    this.includeTemplates = true,
    this.backgroundColor = const Color(0xFFFAFAFA),
    this.jpgQuality = 92,
  }) : assert(jpgQuality >= 1 && jpgQuality <= 100);

  /// Target file format (`PNG` or `JPG`).
  final ExportFormat format;

  /// Output resolution scale (`1x` or `2x`).
  final ExportScale scale;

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
    bool? includeBackground,
    bool? includeTemplates,
    Color? backgroundColor,
    int? jpgQuality,
  }) {
    return ExportOptions(
      format: format ?? this.format,
      scale: scale ?? this.scale,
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
        other.includeBackground == includeBackground &&
        other.includeTemplates == includeTemplates &&
        other.backgroundColor == backgroundColor &&
        other.jpgQuality == jpgQuality;
  }

  @override
  int get hashCode => Object.hash(
    format,
    scale,
    includeBackground,
    includeTemplates,
    backgroundColor,
    jpgQuality,
  );
}
