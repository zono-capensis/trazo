import 'package:material_ui/material_ui.dart';

import '../models/symmetry_mode.dart';

/// Compact dark-mode popover for selecting mirror / radial symmetry mode
/// (`Off`, `Vertical`, `Horizontal`, `Cuadrante`, `Radial` with configurable
/// axes).
class SymmetryPanel extends StatelessWidget {
  /// Creates a [SymmetryPanel].
  const SymmetryPanel({
    super.key,
    required this.symmetryMode,
    required this.radialAxes,
    required this.onSymmetryModeChanged,
    required this.onRadialAxesChanged,
  });

  final SymmetryMode symmetryMode;
  final int radialAxes;
  final ValueChanged<SymmetryMode> onSymmetryModeChanged;
  final ValueChanged<int> onRadialAxesChanged;

  IconData _iconFor(SymmetryMode mode) {
    return switch (mode) {
      SymmetryMode.off => Icons.block_outlined,
      SymmetryMode.vertical => Icons.flip,
      SymmetryMode.horizontal => Icons.vertical_align_center,
      SymmetryMode.quadrant => Icons.grid_view_outlined,
      SymmetryMode.radial => Icons.flare_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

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
        constraints: const BoxConstraints(maxWidth: 300),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Modo espejo y simetría',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: SymmetryMode.values
                    .map<Widget>((SymmetryMode mode) {
                      final bool selected = symmetryMode == mode;
                      return Material(
                        color: selected
                            ? colors.primaryContainer.withValues(alpha: 0.75)
                            : colors.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: selected
                                ? colors.primary
                                : colors.outlineVariant.withValues(alpha: 0.65),
                            width: selected ? 1.6 : 1.0,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: Key('symmetry_${mode.name}'),
                          onTap: () => onSymmetryModeChanged(mode),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  _iconFor(mode),
                                  size: 16,
                                  color: selected
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  mode.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected
                                        ? colors.primary
                                        : colors.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    })
                    .toList(growable: false),
              ),
              if (symmetryMode == SymmetryMode.radial) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  'Ejes radiales',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <int>[4, 6, 8]
                      .map<Widget>((int count) {
                        final bool selected = radialAxes == count;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: OutlinedButton(
                              key: Key('radial_axes_$count'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: selected
                                    ? colors.primaryContainer.withValues(
                                        alpha: 0.65,
                                      )
                                    : null,
                                side: BorderSide(
                                  color: selected
                                      ? colors.primary
                                      : colors.outlineVariant,
                                ),
                              ),
                              onPressed: () => onRadialAxesChanged(count),
                              child: Text('$count'),
                            ),
                          ),
                        );
                      })
                      .toList(growable: false),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact popover for adjusting paint-bucket flood-fill color tolerance.
class FillSettingsPanel extends StatelessWidget {
  /// Creates a [FillSettingsPanel].
  const FillSettingsPanel({
    super.key,
    required this.tolerance,
    required this.onToleranceChanged,
  });

  final double tolerance;
  final ValueChanged<double> onToleranceChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surface,
      elevation: 8,
      shadowColor: const Color(0x28000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 268,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Bote de pintura',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  Text(
                    '${(tolerance * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Tolerancia de color (toca un área cerrada para rellenar)',
                style: TextStyle(
                  fontSize: 11,
                  color: colors.onSurfaceVariant,
                ),
              ),
              Slider(
                key: const Key('fill_tolerance_slider'),
                value: tolerance.clamp(0.0, 0.8),
                min: 0.0,
                max: 0.8,
                onChanged: onToleranceChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
