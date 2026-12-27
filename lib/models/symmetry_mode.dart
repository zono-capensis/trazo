/// Mirror / symmetry modes for assisted symmetric drawing.
enum SymmetryMode {
  /// Symmetry disabled (normal single-stroke drawing).
  off,

  /// Left ↔ right reflection across a central vertical axis.
  vertical,

  /// Top ↔ bottom reflection across a central horizontal axis.
  horizontal,

  /// Four-quadrant reflection across both vertical and horizontal axes.
  quadrant,

  /// Rotational radial symmetry with configurable axis count (e.g. 4, 6, 8).
  radial;

  /// Serializes this mode to a JSON string.
  String toJson() => name;

  /// Deserializes a [SymmetryMode] from JSON or throws [FormatException].
  static SymmetryMode fromJson(String value) {
    for (final SymmetryMode mode in SymmetryMode.values) {
      if (mode.name == value) {
        return mode;
      }
    }
    throw FormatException('Unknown SymmetryMode value: "$value"');
  }

  /// Human-readable Spanish label for UI controls.
  String get label {
    return switch (this) {
      SymmetryMode.off => 'Off',
      SymmetryMode.vertical => 'Vertical',
      SymmetryMode.horizontal => 'Horizontal',
      SymmetryMode.quadrant => 'Cuadrante',
      SymmetryMode.radial => 'Radial',
    };
  }
}
