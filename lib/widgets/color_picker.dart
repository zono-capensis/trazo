import 'package:flutter/services.dart'
    show
        FilteringTextInputFormatter,
        LengthLimitingTextInputFormatter,
        TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../models/color_palette.dart';

/// Floating color picker panel featuring:
/// - Quick-access curated color swatches
/// - Recent colors row updated as new colors are used
/// - Persistent user-saved [ColorPalette]s (create, save color, remove color/palette)
/// - Free HSV picker (2D Saturation/Value canvas + Hue/Saturation/Value sliders)
/// - Live HEX (`#RRGGBB`) input field
class ColorPickerPanel extends StatefulWidget {
  /// Creates a [ColorPickerPanel].
  const ColorPickerPanel({
    super.key,
    required this.selectedColor,
    required this.recentColors,
    required this.onColorChanged,
    required this.onColorCommitted,
    this.savedPalettes = const <ColorPalette>[],
    this.onCreatePalette,
    this.onAddColorToPalette,
    this.onRemoveColorFromPalette,
    this.onDeletePalette,
  });

  /// Currently selected ink color.
  final Color selectedColor;

  /// Ordered list of recently used colors (most recent first).
  final List<Color> recentColors;

  /// Fired continuously while scrubbing HSV sliders or the 2D picker.
  final ValueChanged<Color> onColorChanged;

  /// Fired when a color choice is finalized (swatch tap, valid HEX, drag end).
  final ValueChanged<Color> onColorCommitted;

  /// Globally persisted user color palettes.
  final List<ColorPalette> savedPalettes;

  /// Creates a new saved palette with the entered name.
  final ValueChanged<String>? onCreatePalette;

  /// Saves a color into the specified palette.
  final void Function(String paletteId, Color color)? onAddColorToPalette;

  /// Removes a color from the specified palette.
  final void Function(String paletteId, Color color)? onRemoveColorFromPalette;

  /// Deletes the specified saved palette.
  final ValueChanged<String>? onDeletePalette;

  /// Curated quick-access palette optimized for sketching, notes, and
  /// collaborative whiteboarding.
  static const List<Color> quickPalette = <Color>[
    Color(0xFF1A1A1A), // Ink Black
    Color(0xFF52525B), // Graphite Gray
    Color(0xFF94A3B8), // Cool Slate
    Color(0xFFDC2626), // Crimson
    Color(0xFFEA580C), // Tangelo Orange
    Color(0xFFF59E0B), // Amber Highlighter
    Color(0xFF16A34A), // Forest Green
    Color(0xFF0D9488), // Teal
    Color(0xFF0284C7), // Sky Blue
    Color(0xFF2563EB), // Royal Blue
    Color(0xFF4F46E5), // Indigo
    Color(0xFF9333EA), // Violet
    Color(0xFFDB2777), // Magenta
    Color(0xFF78350F), // Warm Brown
  ];

  /// Formats [color] as an uppercase 6-digit hex string without `#` (e.g. `1A1A1A`).
  static String formatHex(Color color) {
    final int rgb = color.toARGB32() & 0x00FFFFFF;
    return rgb.toRadixString(16).toUpperCase().padLeft(6, '0');
  }

  /// Attempts to parse a 6-digit hex string (with or without leading `#`).
  static Color? parseHex(String input) {
    final String cleaned = input.trim().replaceFirst('#', '');
    if (cleaned.length != 6) {
      return null;
    }
    final int? value = int.tryParse(cleaned, radix: 16);
    if (value == null) {
      return null;
    }
    return Color(0xFF000000 | value);
  }

  @override
  State<ColorPickerPanel> createState() => _ColorPickerPanelState();
}

class _ColorPickerPanelState extends State<ColorPickerPanel> {
  late HSVColor _hsv;
  late TextEditingController _hexController;
  final TextEditingController _paletteNameController = TextEditingController();
  final FocusNode _hexFocusNode = FocusNode();
  bool _hexHasError = false;
  bool _creatingPalette = false;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.selectedColor);
    _hexController = TextEditingController(
      text: ColorPickerPanel.formatHex(widget.selectedColor),
    );
  }

  @override
  void didUpdateWidget(covariant ColorPickerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedColor.toARGB32() !=
        widget.selectedColor.toARGB32()) {
      final Color currentFromHsv = _hsv.toColor();
      if (currentFromHsv.toARGB32() != widget.selectedColor.toARGB32()) {
        _hsv = HSVColor.fromColor(widget.selectedColor);
      }
      if (!_hexFocusNode.hasFocus) {
        final String formatted = ColorPickerPanel.formatHex(
          widget.selectedColor,
        );
        if (_hexController.text != formatted) {
          _hexController.text = formatted;
        }
        _hexHasError = false;
      }
    }
  }

  @override
  void dispose() {
    _hexController.dispose();
    _paletteNameController.dispose();
    _hexFocusNode.dispose();
    super.dispose();
  }

  void _submitNewPalette() {
    final String name = _paletteNameController.text.trim();
    if (name.isEmpty) {
      return;
    }
    widget.onCreatePalette?.call(name);
    setState(() {
      _paletteNameController.clear();
      _creatingPalette = false;
    });
  }

  void _updateHsv(HSVColor next, {bool commit = false}) {
    final Color nextColor = next.toColor();
    setState(() {
      _hsv = next;
      _hexHasError = false;
      final String formatted = ColorPickerPanel.formatHex(nextColor);
      if (_hexController.text != formatted) {
        _hexController.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      }
    });
    widget.onColorChanged(nextColor);
    if (commit) {
      widget.onColorCommitted(nextColor);
    }
  }

  void _selectSwatch(Color color) {
    _hexFocusNode.unfocus();
    setState(() {
      _hsv = HSVColor.fromColor(color);
      _hexHasError = false;
      _hexController.text = ColorPickerPanel.formatHex(color);
    });
    widget.onColorChanged(color);
    widget.onColorCommitted(color);
  }

  void _handleHexChanged(String value) {
    final Color? parsed = ColorPickerPanel.parseHex(value);
    if (parsed == null) {
      setState(() {
        _hexHasError = value.trim().isNotEmpty;
      });
      return;
    }
    setState(() {
      _hsv = HSVColor.fromColor(parsed);
      _hexHasError = false;
    });
    widget.onColorChanged(parsed);
    widget.onColorCommitted(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color previewColor = _hsv.toColor();

    return Material(
      color: colors.surface,
      elevation: 8,
      shadowColor: const Color(0x28000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320, maxHeight: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Preview + HEX input row
              Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: previewColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colors.outlineVariant,
                        width: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        key: const Key('color_hex_input'),
                        controller: _hexController,
                        focusNode: _hexFocusNode,
                        onChanged: _handleHexChanged,
                        onSubmitted: _handleHexChanged,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.allow(
                            RegExp('[0-9a-fA-F#]'),
                          ),
                          LengthLimitingTextInputFormatter(7),
                        ],
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.8,
                        ),
                        decoration: InputDecoration(
                          prefixText: '#',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          hintText: 'RRGGBB',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: _hexHasError
                                  ? colors.error
                                  : colors.outlineVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              if (widget.recentColors.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                _SectionLabel(label: 'Recientes', color: colors.onSurfaceVariant),
                const SizedBox(height: 6),
                Wrap(
                  key: const Key('recent_colors_row'),
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.recentColors
                      .map<Widget>(
                        (Color color) => _ColorSwatchDot(
                          color: color,
                          isSelected:
                              color.toARGB32() == previewColor.toARGB32(),
                          size: 26,
                          onTap: () => _selectSwatch(color),
                        ),
                      )
                      .toList(growable: false),
                ),
              ],

              const SizedBox(height: 12),
              _SectionLabel(
                label: 'Paleta rápida',
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Wrap(
                key: const Key('quick_palette_grid'),
                spacing: 8,
                runSpacing: 8,
                children: ColorPickerPanel.quickPalette
                    .map<Widget>(
                      (Color color) => _ColorSwatchDot(
                        color: color,
                        isSelected: color.toARGB32() == previewColor.toARGB32(),
                        size: 28,
                        onTap: () => _selectSwatch(color),
                      ),
                    )
                    .toList(growable: false),
              ),

              const SizedBox(height: 14),
              _SectionLabel(
                label: 'Selector libre (HSV)',
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 8),

              // 2D Saturation / Value interactive area
              _SaturationValueBox(
                hsv: _hsv,
                onChanged: (HSVColor next) => _updateHsv(next),
                onChangeEnd: (HSVColor next) => _updateHsv(next, commit: true),
              ),

              const SizedBox(height: 10),

              // Hue rainbow slider
              _HsvGradientSlider(
                sliderKey: const Key('hsv_hue_slider'),
                label: 'Tono',
                valueText: '${_hsv.hue.round()}°',
                value: _hsv.hue,
                min: 0.0,
                max: 360.0,
                gradient: const LinearGradient(
                  colors: <Color>[
                    Color(0xFFFF0000),
                    Color(0xFFFFFF00),
                    Color(0xFF00FF00),
                    Color(0xFF00FFFF),
                    Color(0xFF0000FF),
                    Color(0xFFFF00FF),
                    Color(0xFFFF0000),
                  ],
                ),
                onChanged: (double hue) => _updateHsv(_hsv.withHue(hue)),
                onChangeEnd: (double hue) =>
                    _updateHsv(_hsv.withHue(hue), commit: true),
              ),

              const SizedBox(height: 6),

              // Saturation slider
              _HsvGradientSlider(
                sliderKey: const Key('hsv_saturation_slider'),
                label: 'Saturación',
                valueText: '${(_hsv.saturation * 100).round()}%',
                value: _hsv.saturation,
                min: 0.0,
                max: 1.0,
                gradient: LinearGradient(
                  colors: <Color>[
                    _hsv.withSaturation(0.0).toColor(),
                    _hsv.withSaturation(1.0).toColor(),
                  ],
                ),
                onChanged: (double s) => _updateHsv(_hsv.withSaturation(s)),
                onChangeEnd: (double s) =>
                    _updateHsv(_hsv.withSaturation(s), commit: true),
              ),

              const SizedBox(height: 6),

              // Value (brightness) slider
              _HsvGradientSlider(
                sliderKey: const Key('hsv_value_slider'),
                label: 'Brillo',
                valueText: '${(_hsv.value * 100).round()}%',
                value: _hsv.value,
                min: 0.0,
                max: 1.0,
                gradient: LinearGradient(
                  colors: <Color>[
                    const Color(0xFF000000),
                    _hsv.withValue(1.0).toColor(),
                  ],
                ),
                onChanged: (double v) => _updateHsv(_hsv.withValue(v)),
                onChangeEnd: (double v) =>
                    _updateHsv(_hsv.withValue(v), commit: true),
              ),

              if (widget.onCreatePalette != null ||
                  widget.savedPalettes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Divider(
                  height: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _SectionLabel(
                        label: 'Paletas guardadas',
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (widget.onCreatePalette != null)
                      TextButton.icon(
                        key: const Key('create_palette_button'),
                        onPressed: () {
                          setState(() {
                            _creatingPalette = !_creatingPalette;
                            if (!_creatingPalette) {
                              _paletteNameController.clear();
                            }
                          });
                        },
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: Icon(
                          _creatingPalette ? Icons.close : Icons.add,
                          size: 14,
                        ),
                        label: Text(
                          _creatingPalette ? 'Cancelar' : 'Nueva',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
                if (_creatingPalette) ...<Widget>[
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            key: const Key('new_palette_name_input'),
                            controller: _paletteNameController,
                            onSubmitted: (_) => _submitNewPalette(),
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              hintText: 'Nombre de la paleta',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        key: const Key('confirm_create_palette_button'),
                        onPressed: _submitNewPalette,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text(
                          'Crear',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
                if (widget.savedPalettes.isEmpty && !_creatingPalette)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Crea una paleta para guardar tus colores favoritos.',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  ...widget.savedPalettes.map<Widget>((ColorPalette palette) {
                    return Container(
                      key: Key('saved_palette_${palette.id}'),
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colors.outlineVariant.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  palette.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ),
                              if (widget.onAddColorToPalette != null)
                                Tooltip(
                                  message: 'Guardar color actual en esta paleta',
                                  child: InkWell(
                                    key: Key('palette_add_color_${palette.id}'),
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => widget.onAddColorToPalette!(
                                      palette.id,
                                      previewColor,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        Icons.add_circle_outline,
                                        size: 16,
                                        color: colors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              if (widget.onDeletePalette != null)
                                Tooltip(
                                  message: 'Eliminar paleta',
                                  child: InkWell(
                                    key: Key('palette_delete_${palette.id}'),
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () =>
                                        widget.onDeletePalette!(palette.id),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (palette.colors.isEmpty)
                            Text(
                              'Sin colores aún — toca + para guardar el actual.',
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.onSurfaceVariant,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: palette.colorValues
                                  .map<Widget>((Color color) {
                                    final String hex =
                                        ColorPickerPanel.formatHex(color);
                                    return Stack(
                                      clipBehavior: Clip.none,
                                      children: <Widget>[
                                        _ColorSwatchDot(
                                          color: color,
                                          isSelected:
                                              color.toARGB32() ==
                                              previewColor.toARGB32(),
                                          size: 26,
                                          onTap: () => _selectSwatch(color),
                                        ),
                                        if (widget.onRemoveColorFromPalette !=
                                            null)
                                          Positioned(
                                            right: -4,
                                            top: -4,
                                            child: GestureDetector(
                                              key: Key(
                                                'palette_remove_color_${palette.id}_$hex',
                                              ),
                                              onTap: () =>
                                                  widget.onRemoveColorFromPalette!(
                                                    palette.id,
                                                    color,
                                                  ),
                                              child: Container(
                                                width: 13,
                                                height: 13,
                                                decoration: BoxDecoration(
                                                  color: colors.surface,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: colors.outlineVariant,
                                                  ),
                                                ),
                                                child: Icon(
                                                  Icons.close,
                                                  size: 9,
                                                  color: colors.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  })
                                  .toList(growable: false),
                            ),
                        ],
                      ),
                    );
                  }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: color,
        letterSpacing: 0.2,
      ),
    );
  }
}

class _ColorSwatchDot extends StatelessWidget {
  const _ColorSwatchDot({
    required this.color,
    required this.isSelected,
    required this.size,
    required this.onTap,
  });

  final Color color;
  final bool isSelected;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? scheme.primary : scheme.outlineVariant,
            width: isSelected ? 2.5 : 1.0,
          ),
          boxShadow: isSelected
              ? <BoxShadow>[
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.30),
                    blurRadius: 4,
                  ),
                ]
              : null,
        ),
      ),
    );
  }
}

class _SaturationValueBox extends StatelessWidget {
  const _SaturationValueBox({
    required this.hsv,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;
  final ValueChanged<HSVColor> onChangeEnd;

  HSVColor _hsvAtOffset(Offset localPosition, Size size) {
    final double saturation = (localPosition.dx / size.width).clamp(0.0, 1.0);
    final double value = (1.0 - (localPosition.dy / size.height)).clamp(
      0.0,
      1.0,
    );
    return hsv.withSaturation(saturation).withValue(value);
  }

  @override
  Widget build(BuildContext context) {
    final Color pureHue = HSVColor.fromAHSV(1.0, hsv.hue, 1.0, 1.0).toColor();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        const double height = 112.0;
        final Size boxSize = Size(width, height);
        final Offset indicator = Offset(
          hsv.saturation * width,
          (1.0 - hsv.value) * height,
        );

        return GestureDetector(
          key: const Key('hsv_sv_box'),
          onPanDown: (DragDownDetails details) {
            onChanged(_hsvAtOffset(details.localPosition, boxSize));
          },
          onPanUpdate: (DragUpdateDetails details) {
            onChanged(_hsvAtOffset(details.localPosition, boxSize));
          },
          onPanEnd: (_) {
            onChangeEnd(hsv);
          },
          onTapUp: (TapUpDetails details) {
            onChangeEnd(_hsvAtOffset(details.localPosition, boxSize));
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[const Color(0xFFFFFFFF), pureHue],
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0x00000000),
                          Color(0xFF000000),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: (indicator.dx - 8).clamp(0.0, width - 16),
                    top: (indicator.dy - 8).clamp(0.0, height - 16),
                    child: IgnorePointer(
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: hsv.toColor(),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFFFFFFFF),
                            width: 2.2,
                          ),
                          boxShadow: const <BoxShadow>[
                            BoxShadow(
                              color: Color(0x55000000),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HsvGradientSlider extends StatelessWidget {
  const _HsvGradientSlider({
    required this.sliderKey,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.gradient,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Key sliderKey;
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final Gradient gradient;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 26,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                height: 10,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  gradient: gradient,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                    width: 0.8,
                  ),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 10,
                  activeTrackColor: const Color(0x00000000),
                  inactiveTrackColor: const Color(0x00000000),
                  thumbColor: colors.surface,
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 8,
                    elevation: 2,
                  ),
                ),
                child: Slider(
                  key: sliderKey,
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
