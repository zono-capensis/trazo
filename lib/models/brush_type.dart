/// Supported drawing tools and brush styles in Trazo.
///
/// Serialized as lowercase enum names (`"pen"`, `"pencil"`, `"marker"`,
/// `"airbrush"`, `"eraser"`) for compact, readable JSON synchronization.
enum BrushType {
  /// Clean, crisp ink pen with smooth pressure-sensitive width.
  pen,

  /// Soft graphite pencil whose opacity and subtle grain react to pressure.
  pencil,

  /// Semi-transparent highlighter/marker with uniform alpha layering.
  marker,

  /// Soft feathered airbrush with low accumulative opacity for smooth shading.
  airbrush,

  /// True eraser removing ink along the stroke path.
  eraser;

  /// Serializes this [BrushType] to a JSON-compatible string.
  String toJson() => name;

  /// Deserializes a [BrushType] from its JSON string representation.
  ///
  /// Throws a [FormatException] if [value] does not match a known brush type.
  static BrushType fromJson(String value) {
    for (final BrushType brush in BrushType.values) {
      if (brush.name == value) {
        return brush;
      }
    }
    throw FormatException('Unknown BrushType value: "$value"');
  }

  /// Human-readable Spanish label for UI tooltips and accessibility.
  String get label {
    return switch (this) {
      BrushType.pen => 'Pluma',
      BrushType.pencil => 'Lápiz',
      BrushType.marker => 'Marcador',
      BrushType.airbrush => 'Aerógrafo',
      BrushType.eraser => 'Borrador',
    };
  }
}
