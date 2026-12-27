import 'dart:ui' show BlendMode;

/// Layer compositing blend modes supported by [DrawingLayer], serializable to
/// JSON for cross-tablet synchronization and local document persistence.
enum LayerBlendMode {
  normal,
  multiply,
  screen,
  overlay,
  add;

  /// Serializes this blend mode to its canonical lowercase JSON string.
  String toJson() => name;

  /// Deserializes a [LayerBlendMode] from JSON or throws [FormatException].
  static LayerBlendMode fromJson(String value) {
    for (final LayerBlendMode mode in LayerBlendMode.values) {
      if (mode.name == value) {
        return mode;
      }
    }
    throw FormatException('Unknown LayerBlendMode value: "$value"');
  }

  /// Maps to Flutter's [BlendMode] for `Canvas.saveLayer` compositing.
  BlendMode get flutterBlendMode {
    return switch (this) {
      LayerBlendMode.normal => BlendMode.srcOver,
      LayerBlendMode.multiply => BlendMode.multiply,
      LayerBlendMode.screen => BlendMode.screen,
      LayerBlendMode.overlay => BlendMode.overlay,
      LayerBlendMode.add => BlendMode.plus,
    };
  }

  /// Human-readable Spanish label for the Layers panel dropdown.
  String get label {
    return switch (this) {
      LayerBlendMode.normal => 'Normal',
      LayerBlendMode.multiply => 'Multiplicar',
      LayerBlendMode.screen => 'Trama',
      LayerBlendMode.overlay => 'Superponer',
      LayerBlendMode.add => 'Añadir',
    };
  }
}
