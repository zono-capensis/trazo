import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show immutable;

/// A single sampled point along a [Stroke], captured from stylus or touch input.
///
/// All fields are strictly typed and JSON-serializable for future real-time
/// synchronization (WebSockets / CRDT).
@immutable
class StrokePoint {
  /// Creates an immutable [StrokePoint].
  const StrokePoint({
    required this.x,
    required this.y,
    required this.pressure,
    required this.tilt,
    required this.timestamp,
  });

  /// Deserializes a [StrokePoint] from a JSON map.
  factory StrokePoint.fromJson(Map<String, dynamic> json) {
    return StrokePoint(
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      pressure: (json['pressure'] as num).toDouble(),
      tilt: (json['tilt'] as num).toDouble(),
      timestamp: (json['timestamp'] as num).toInt(),
    );
  }

  /// Horizontal coordinate in logical canvas space.
  final double x;

  /// Vertical coordinate in logical canvas space.
  final double y;

  /// Normalized stylus pressure in the range `[0.0, 1.0]`.
  final double pressure;

  /// Stylus tilt angle in radians (`0.0` when perpendicular to the screen).
  final double tilt;

  /// Capture timestamp in microseconds since Unix epoch.
  final int timestamp;

  /// Returns this point's position as a Flutter [Offset].
  Offset get offset => Offset(x, y);

  /// Returns a copy of this point with the specified fields replaced.
  StrokePoint copyWith({
    double? x,
    double? y,
    double? pressure,
    double? tilt,
    int? timestamp,
  }) {
    return StrokePoint(
      x: x ?? this.x,
      y: y ?? this.y,
      pressure: pressure ?? this.pressure,
      tilt: tilt ?? this.tilt,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  /// Serializes this [StrokePoint] to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'x': x,
      'y': y,
      'pressure': pressure,
      'tilt': tilt,
      'timestamp': timestamp,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is StrokePoint &&
        other.x == x &&
        other.y == y &&
        other.pressure == pressure &&
        other.tilt == tilt &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(x, y, pressure, tilt, timestamp);

  @override
  String toString() {
    return 'StrokePoint(x: $x, y: $y, pressure: $pressure, '
        'tilt: $tilt, timestamp: $timestamp)';
  }
}
