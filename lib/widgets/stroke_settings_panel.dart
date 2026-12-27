import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../canvas/stroke_painter.dart';
import '../models/brush_type.dart';
import '../models/stroke_point.dart';
import '../state/tool_state.dart';

/// Floating settings popover allowing dynamic adjustment of base `strokeWidth`
/// and `opacity` with a live brush preview rendered by [StrokeRenderer].
class StrokeSettingsPanel extends StatelessWidget {
  /// Creates a [StrokeSettingsPanel].
  const StrokeSettingsPanel({
    super.key,
    required this.brushType,
    required this.color,
    required this.strokeWidth,
    required this.opacity,
    required this.onStrokeWidthChanged,
    required this.onOpacityChanged,
  });

  /// Currently selected brush tool.
  final BrushType brushType;

  /// Currently selected ink color.
  final Color color;

  /// Current base stroke width in logical pixels.
  final double strokeWidth;

  /// Current stroke opacity in `[0.05, 1.0]`.
  final double opacity;

  /// Callback invoked when the stroke width slider changes.
  final ValueChanged<double> onStrokeWidthChanged;

  /// Callback invoked when the opacity slider changes.
  final ValueChanged<double> onOpacityChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isEraser = brushType == BrushType.eraser;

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
        width: 276,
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
                    brushType.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  Text(
                    '${strokeWidth.toStringAsFixed(1)} px',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Live brush curve preview
              Container(
                height: 54,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAFAFA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: CustomPaint(
                  painter: _BrushPreviewPainter(
                    brushType: brushType,
                    color: isEraser ? colors.outline : color,
                    strokeWidth: strokeWidth,
                    opacity: isEraser ? 0.55 : opacity,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Stroke width slider
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Grosor',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '${strokeWidth.toStringAsFixed(1)} px',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ],
              ),
              Slider(
                key: const Key('stroke_width_slider'),
                value: strokeWidth.clamp(
                  ToolController.minStrokeWidth,
                  ToolController.maxStrokeWidth,
                ),
                min: ToolController.minStrokeWidth,
                max: ToolController.maxStrokeWidth,
                onChanged: onStrokeWidthChanged,
              ),

              // Opacity slider (disabled for eraser)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Opacidad',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isEraser
                          ? colors.onSurfaceVariant.withValues(alpha: 0.45)
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    isEraser ? '—' : '${(opacity * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isEraser
                          ? colors.onSurfaceVariant.withValues(alpha: 0.45)
                          : colors.onSurface,
                    ),
                  ),
                ],
              ),
              Slider(
                key: const Key('stroke_opacity_slider'),
                value: opacity.clamp(
                  ToolController.minOpacity,
                  ToolController.maxOpacity,
                ),
                min: ToolController.minOpacity,
                max: ToolController.maxOpacity,
                onChanged: isEraser ? null : onOpacityChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrushPreviewPainter extends CustomPainter {
  const _BrushPreviewPainter({
    required this.brushType,
    required this.color,
    required this.strokeWidth,
    required this.opacity,
  });

  final BrushType brushType;
  final Color color;
  final double strokeWidth;
  final double opacity;

  static const StrokeRenderer _renderer = StrokeRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    final double paddingX = 24.0;
    final double spanX = math.max(10.0, size.width - (paddingX * 2));
    final double centerY = size.height * 0.5;
    final double amplitude = size.height * 0.22;

    const int sampleCount = 16;
    final List<StrokePoint> previewPoints = List<StrokePoint>.generate(
      sampleCount,
      (int i) {
        final double t = i / (sampleCount - 1);
        final double x = paddingX + (spanX * t);
        final double y = centerY + (math.sin(t * math.pi * 2.0) * amplitude);
        // Smooth bell curve pressure profile so width variation is visible.
        final double pressure = 0.25 + (0.75 * math.sin(t * math.pi));
        return StrokePoint(
          x: x,
          y: y,
          pressure: pressure,
          tilt: 0.0,
          timestamp: i,
        );
      },
      growable: false,
    );

    _renderer.paintStrokePoints(
      canvas,
      points: previewPoints,
      color: color,
      baseWidth: strokeWidth.clamp(1.0, 26.0),
      brushType: brushType == BrushType.eraser ? BrushType.pen : brushType,
      isEraser: false,
      opacity: opacity,
    );
  }

  @override
  bool shouldRepaint(covariant _BrushPreviewPainter oldDelegate) {
    return oldDelegate.brushType != brushType ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.opacity != opacity;
  }
}
