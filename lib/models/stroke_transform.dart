import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show immutable;

import 'stroke.dart';
import 'stroke_point.dart';

/// Immutable, JSON-serializable 2D affine transform (translation, uniform
/// proportional scale, and rotation around a scene-space pivot) applied to
/// selected [Stroke]s.
@immutable
class StrokeTransform {
  /// Creates a [StrokeTransform].
  const StrokeTransform({
    this.pivotX = 0.0,
    this.pivotY = 0.0,
    this.translateX = 0.0,
    this.translateY = 0.0,
    this.scale = 1.0,
    this.rotation = 0.0,
    this.flipHorizontal = false,
    this.flipVertical = false,
  }) : assert(scale > 0.0);

  /// Creates an identity transform anchored at [pivot].
  factory StrokeTransform.identity({Offset pivot = Offset.zero}) {
    return StrokeTransform(pivotX: pivot.dx, pivotY: pivot.dy);
  }

  /// Deserializes a [StrokeTransform] from a JSON map.
  factory StrokeTransform.fromJson(Map<String, dynamic> json) {
    return StrokeTransform(
      pivotX: (json['pivotX'] as num).toDouble(),
      pivotY: (json['pivotY'] as num).toDouble(),
      translateX: (json['translateX'] as num).toDouble(),
      translateY: (json['translateY'] as num).toDouble(),
      scale: (json['scale'] as num).toDouble().clamp(minScale, maxScale),
      rotation: (json['rotation'] as num).toDouble(),
      flipHorizontal: (json['flipHorizontal'] as bool?) ?? false,
      flipVertical: (json['flipVertical'] as bool?) ?? false,
    );
  }

  /// Minimum uniform scale factor allowed by the transform box.
  static const double minScale = 0.15;

  /// Maximum uniform scale factor allowed by the transform box.
  static const double maxScale = 8.0;

  /// Minimum resulting stroke `baseWidth` after scaling.
  static const double minStrokeWidth = 0.5;

  /// Maximum resulting stroke `baseWidth` after scaling.
  static const double maxStrokeWidth = 120.0;

  /// Pivot horizontal coordinate in scene space (typically selection center).
  final double pivotX;

  /// Pivot vertical coordinate in scene space (typically selection center).
  final double pivotY;

  /// Horizontal translation delta in scene space.
  final double translateX;

  /// Vertical translation delta in scene space.
  final double translateY;

  /// Proportional scale factor around pivot (`1.0` = unchanged).
  final double scale;

  /// Clockwise rotation angle in radians around the translated pivot.
  final double rotation;

  /// Mirrors points horizontally across the selection center.
  final bool flipHorizontal;

  /// Mirrors points vertically across the selection center.
  final bool flipVertical;

  /// Original pivot as a Flutter [Offset].
  Offset get pivot => Offset(pivotX, pivotY);

  /// Translation delta as a Flutter [Offset].
  Offset get translation => Offset(translateX, translateY);

  /// Transformed center point (`pivot + translation`).
  Offset get transformedPivot => Offset(pivotX + translateX, pivotY + translateY);

  /// Whether this transform produces no geometric change.
  bool get isIdentity =>
      translateX.abs() < 1e-4 &&
      translateY.abs() < 1e-4 &&
      (scale - 1.0).abs() < 1e-4 &&
      rotation.abs() < 1e-4 &&
      !flipHorizontal &&
      !flipVertical;

  /// Maps a scene-space [point] through scale -> flip -> rotate -> translate.
  Offset transformPoint(Offset point) {
    double dx = (point.dx - pivotX) * scale;
    double dy = (point.dy - pivotY) * scale;
    if (flipHorizontal) {
      dx = -dx;
    }
    if (flipVertical) {
      dy = -dy;
    }
    final double cosA = math.cos(rotation);
    final double sinA = math.sin(rotation);
    return Offset(
      pivotX + translateX + (dx * cosA) - (dy * sinA),
      pivotY + translateY + (dx * sinA) + (dy * cosA),
    );
  }

  /// Inverse-maps a transformed scene-space [point] back into untransformed
  /// original selection coordinates (used for rotated bounding-box hit tests).
  Offset inverseTransformPoint(Offset point) {
    final double tx = point.dx - (pivotX + translateX);
    final double ty = point.dy - (pivotY + translateY);
    final double cosA = math.cos(-rotation);
    final double sinA = math.sin(-rotation);
    double rx = (tx * cosA) - (ty * sinA);
    double ry = (tx * sinA) + (ty * cosA);
    if (flipHorizontal) {
      rx = -rx;
    }
    if (flipVertical) {
      ry = -ry;
    }
    final double invScale = 1.0 / scale;
    return Offset(pivotX + (rx * invScale), pivotY + (ry * invScale));
  }

  /// Applies this transform directly to every [StrokePoint] of [stroke] and
  /// scales `baseWidth` proportionally so the resulting [Stroke] is real
  /// serializable geometry ready for JSON persistence and WebSocket sync.
  Stroke applyToStroke(
    Stroke stroke, {
    String? newId,
    int? newTimestamp,
  }) {
    final List<StrokePoint> nextPoints = stroke.points
        .map<StrokePoint>((StrokePoint pt) {
          final Offset mapped = transformPoint(pt.offset);
          return pt.copyWith(x: mapped.dx, y: mapped.dy);
        })
        .toList(growable: false);

    final double nextWidth = (stroke.baseWidth * scale).clamp(
      minStrokeWidth,
      maxStrokeWidth,
    );

    return stroke.copyWith(
      id: newId ?? stroke.id,
      points: nextPoints,
      baseWidth: nextWidth,
      timestamp: newTimestamp ?? stroke.timestamp,
    );
  }

  /// Returns a copy with specified fields replaced.
  StrokeTransform copyWith({
    double? pivotX,
    double? pivotY,
    double? translateX,
    double? translateY,
    double? scale,
    double? rotation,
    bool? flipHorizontal,
    bool? flipVertical,
  }) {
    return StrokeTransform(
      pivotX: pivotX ?? this.pivotX,
      pivotY: pivotY ?? this.pivotY,
      translateX: translateX ?? this.translateX,
      translateY: translateY ?? this.translateY,
      scale: (scale ?? this.scale).clamp(minScale, maxScale),
      rotation: rotation ?? this.rotation,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      flipVertical: flipVertical ?? this.flipVertical,
    );
  }

  /// Serializes this [StrokeTransform] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'pivotX': pivotX,
      'pivotY': pivotY,
      'translateX': translateX,
      'translateY': translateY,
      'scale': scale,
      'rotation': rotation,
      'flipHorizontal': flipHorizontal,
      'flipVertical': flipVertical,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is StrokeTransform &&
        other.pivotX == pivotX &&
        other.pivotY == pivotY &&
        other.translateX == translateX &&
        other.translateY == translateY &&
        other.scale == scale &&
        other.rotation == rotation &&
        other.flipHorizontal == flipHorizontal &&
        other.flipVertical == flipVertical;
  }

  @override
  int get hashCode => Object.hash(
    pivotX,
    pivotY,
    translateX,
    translateY,
    scale,
    rotation,
    flipHorizontal,
    flipVertical,
  );

  @override
  String toString() {
    return 'StrokeTransform(pivot: ($pivotX, $pivotY), '
        'translate: ($translateX, $translateY), '
        'scale: $scale, rotation: $rotation, '
        'flipH: $flipHorizontal, flipV: $flipVertical)';
  }
}
