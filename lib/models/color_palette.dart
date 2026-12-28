import 'dart:math' show Random;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable, listEquals;

/// Immutable, JSON-serializable user-saved color palette persisted globally
/// across all Trazo projects.
@immutable
class ColorPalette {
  /// Creates an immutable [ColorPalette].
  ColorPalette({
    required this.id,
    required this.name,
    List<int> colors = const <int>[],
  }) : colors = List<int>.unmodifiable(
         colors.map<int>((int c) => c | 0xFF000000),
       );

  /// Deserializes a [ColorPalette] from JSON, accepting colors encoded either
  /// as `#RRGGBB` / `RRGGBB` hex strings or 32-bit ARGB integers.
  factory ColorPalette.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawColors =
        (json['colors'] as List<dynamic>?) ?? const <dynamic>[];
    final List<int> parsedColors = <int>[];
    for (final dynamic item in rawColors) {
      final int? argb = parseColorEntry(item);
      if (argb != null) {
        parsedColors.add(argb);
      }
    }
    return ColorPalette(
      id: json['id'] as String,
      name: json['name'] as String,
      colors: parsedColors,
    );
  }

  static final Random _secureRandom = Random.secure();

  /// Generates a unique RFC 4122 version 4 UUID string for a palette.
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

  /// Formats a 32-bit ARGB color integer as `#RRGGBB`.
  static String formatHex(int argb) {
    final int rgb = argb & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).toUpperCase().padLeft(6, '0')}';
  }

  /// Parses either a hex string (`#RRGGBB` / `RRGGBB` / `#AARRGGBB`) or an
  /// integer ARGB value into a normalized opaque 32-bit ARGB integer.
  static int? parseColorEntry(dynamic raw) {
    if (raw is int) {
      return raw | 0xFF000000;
    }
    if (raw is num) {
      return raw.toInt() | 0xFF000000;
    }
    if (raw is String) {
      final String cleaned = raw.trim().replaceFirst('#', '');
      if (cleaned.length == 6 || cleaned.length == 8) {
        final int? parsed = int.tryParse(cleaned, radix: 16);
        if (parsed != null) {
          return parsed | 0xFF000000;
        }
      }
    }
    return null;
  }

  /// Unique palette identifier.
  final String id;

  /// Human-readable palette name (e.g. `"Piel y sombras"`, `"Acuarela"`).
  final String name;

  /// Ordered list of 32-bit ARGB color values (`0xFFRRGGBB`).
  final List<int> colors;

  /// Convenience Flutter [Color] views of [colors].
  List<Color> get colorValues =>
      colors.map<Color>((int c) => Color(c)).toList(growable: false);

  /// Returns a copy with specified fields replaced.
  ColorPalette copyWith({
    String? id,
    String? name,
    List<int>? colors,
  }) {
    return ColorPalette(
      id: id ?? this.id,
      name: name ?? this.name,
      colors: colors ?? this.colors,
    );
  }

  /// Serializes this [ColorPalette] to a JSON-compatible map with readable
  /// `#RRGGBB` hex color entries.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'colors': colors.map<String>(formatHex).toList(growable: false),
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ColorPalette &&
        other.id == id &&
        other.name == name &&
        listEquals(other.colors, colors);
  }

  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(colors));

  @override
  String toString() =>
      'ColorPalette(id: $id, name: $name, colors: ${colors.length})';
}
