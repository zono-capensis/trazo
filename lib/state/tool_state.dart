import 'dart:collection' show UnmodifiableListView;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ChangeNotifier, immutable;

import '../models/brush_type.dart';
import '../models/symmetry_mode.dart';

/// Immutable configuration for an individual brush tool.
@immutable
class BrushPreset {
  /// Creates a [BrushPreset].
  const BrushPreset({
    required this.strokeWidth,
    required this.opacity,
    this.stabilization = 0.0,
  }) : assert(strokeWidth > 0.0),
       assert(opacity >= 0.05 && opacity <= 1.0),
       assert(stabilization >= 0.0 && stabilization <= 1.0);

  /// Base stroke width in logical pixels.
  final double strokeWidth;

  /// Opacity in the range `[0.05, 1.0]`.
  final double opacity;

  /// StreamLine stroke stabilization in the range `[0.0, 1.0]`.
  final double stabilization;

  /// Returns a copy with updated width, opacity, and/or stabilization.
  BrushPreset copyWith({
    double? strokeWidth,
    double? opacity,
    double? stabilization,
  }) {
    return BrushPreset(
      strokeWidth: strokeWidth ?? this.strokeWidth,
      opacity: opacity ?? this.opacity,
      stabilization: stabilization ?? this.stabilization,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is BrushPreset &&
        other.strokeWidth == strokeWidth &&
        other.opacity == opacity &&
        other.stabilization == stabilization;
  }

  @override
  int get hashCode => Object.hash(strokeWidth, opacity, stabilization);
}

/// Manages the active drawing tool, per-brush stroke width and opacity,
/// selected color, recent colors list, and stylus-only palm rejection mode.
class ToolController extends ChangeNotifier {
  /// Creates a [ToolController] with sensible tablet defaults for each brush.
  ToolController({
    BrushType initialBrush = BrushType.pen,
    Color initialColor = const Color(0xFF1A1A1A),
    bool initialStylusOnly = true,
    bool initialQuickShapeEnabled = true,
    this.maxRecentColors = 8,
  }) : assert(maxRecentColors > 0),
       _brushType = initialBrush,
       _color = initialColor,
       _stylusOnly = initialStylusOnly,
       _quickShapeEnabled = initialQuickShapeEnabled,
       _eyedropperActive = false,
       _fillToolActive = false,
       _lassoToolActive = false,
       _fillTolerance = 0.18,
       _symmetryMode = SymmetryMode.off,
       _radialAxes = 6,
       _recentColors = <Color>[initialColor],
       _presets = <BrushType, BrushPreset>{
         BrushType.pen: const BrushPreset(strokeWidth: 3.5, opacity: 1.0),
         BrushType.pencil: const BrushPreset(strokeWidth: 4.0, opacity: 0.85),
         BrushType.marker: const BrushPreset(strokeWidth: 18.0, opacity: 0.50),
         BrushType.airbrush: const BrushPreset(strokeWidth: 26.0, opacity: 0.45),
         BrushType.eraser: const BrushPreset(strokeWidth: 8.0, opacity: 1.0),
       };

  /// Minimum adjustable stroke width in logical pixels.
  static const double minStrokeWidth = 1.0;

  /// Maximum adjustable stroke width in logical pixels.
  static const double maxStrokeWidth = 44.0;

  /// Minimum adjustable stroke opacity.
  static const double minOpacity = 0.05;

  /// Maximum adjustable stroke opacity.
  static const double maxOpacity = 1.0;

  /// Maximum number of colors kept in [recentColors].
  final int maxRecentColors;

  final Map<BrushType, BrushPreset> _presets;
  final List<Color> _recentColors;

  BrushType _brushType;
  Color _color;
  bool _stylusOnly;
  bool _quickShapeEnabled;
  bool _eyedropperActive;
  bool _fillToolActive;
  bool _lassoToolActive;
  double _fillTolerance;
  SymmetryMode _symmetryMode;
  int _radialAxes;

  /// Currently active brush tool.
  BrushType get brushType => _brushType;

  /// Currently selected ink color.
  Color get color => _color;

  /// Base stroke width of the currently active brush.
  double get strokeWidth => _presets[_brushType]!.strokeWidth;

  /// Opacity of the currently active brush.
  double get opacity => _presets[_brushType]!.opacity;

  /// StreamLine stroke stabilization (`0.0..1.0`) of the active brush.
  double get stabilization => _presets[_brushType]!.stabilization;

  /// Whether palm-rejection stylus-only mode is enabled.
  bool get stylusOnly => _stylusOnly;

  /// Whether QuickShape (hold-to-snap assisted shapes) is enabled.
  bool get quickShapeEnabled => _quickShapeEnabled;

  /// Whether the eyedropper color-sampling mode is currently active.
  bool get eyedropperActive => _eyedropperActive;

  /// Whether the flood-fill paint bucket tool is currently active.
  bool get fillToolActive => _fillToolActive;

  /// Whether the freehand lasso selection & transform tool is currently active.
  bool get lassoToolActive => _lassoToolActive;

  /// Color tolerance (`0.0..0.8`) used by the flood-fill paint bucket tool.
  double get fillTolerance => _fillTolerance;

  /// Active mirror / symmetry drawing mode.
  SymmetryMode get symmetryMode => _symmetryMode;

  /// Number of rotational symmetry axes when [symmetryMode] is `radial`.
  int get radialAxes => _radialAxes;

  /// Most recently used colors (most recent first, deduplicated).
  List<Color> get recentColors => UnmodifiableListView<Color>(_recentColors);

  /// Switches the active brush tool (and exits eyedropper/fill/lasso mode if active).
  void selectBrush(BrushType brush) {
    if (_brushType == brush &&
        !_eyedropperActive &&
        !_fillToolActive &&
        !_lassoToolActive) {
      return;
    }
    _brushType = brush;
    _eyedropperActive = false;
    _fillToolActive = false;
    _lassoToolActive = false;
    notifyListeners();
  }

  /// Updates the base stroke width for the currently active brush.
  void setStrokeWidth(double width) {
    final double clamped = width.clamp(minStrokeWidth, maxStrokeWidth);
    final BrushPreset current = _presets[_brushType]!;
    if (current.strokeWidth == clamped) {
      return;
    }
    _presets[_brushType] = current.copyWith(strokeWidth: clamped);
    notifyListeners();
  }

  /// Updates the opacity for the currently active brush.
  void setOpacity(double value) {
    final double clamped = value.clamp(minOpacity, maxOpacity);
    final BrushPreset current = _presets[_brushType]!;
    if (current.opacity == clamped) {
      return;
    }
    _presets[_brushType] = current.copyWith(opacity: clamped);
    notifyListeners();
  }

  /// Updates the StreamLine stabilization (`0.0..1.0`) for the active brush.
  void setStabilization(double value) {
    final double clamped = value.clamp(0.0, 1.0);
    final BrushPreset current = _presets[_brushType]!;
    if (current.stabilization == clamped) {
      return;
    }
    _presets[_brushType] = current.copyWith(stabilization: clamped);
    notifyListeners();
  }

  /// Enables or disables QuickShape assisted shape recognition.
  void setQuickShapeEnabled(bool enabled) {
    if (_quickShapeEnabled == enabled) {
      return;
    }
    _quickShapeEnabled = enabled;
    notifyListeners();
  }

  /// Toggles the canvas eyedropper sampling tool.
  void toggleEyedropper() {
    setEyedropperActive(!_eyedropperActive);
  }

  /// Enables or disables the canvas eyedropper sampling tool.
  void setEyedropperActive(bool active) {
    if (_eyedropperActive == active) {
      return;
    }
    _eyedropperActive = active;
    if (active) {
      _fillToolActive = false;
      _lassoToolActive = false;
    }
    notifyListeners();
  }

  /// Toggles the flood-fill paint bucket tool.
  void toggleFillTool() {
    setFillToolActive(!_fillToolActive);
  }

  /// Enables or disables the flood-fill paint bucket tool.
  void setFillToolActive(bool active) {
    if (_fillToolActive == active) {
      return;
    }
    _fillToolActive = active;
    if (active) {
      _eyedropperActive = false;
      _lassoToolActive = false;
    }
    notifyListeners();
  }

  /// Toggles the freehand lasso selection & transform tool.
  void toggleLassoTool() {
    setLassoToolActive(!_lassoToolActive);
  }

  /// Enables or disables the freehand lasso selection & transform tool.
  void setLassoToolActive(bool active) {
    if (_lassoToolActive == active) {
      return;
    }
    _lassoToolActive = active;
    if (active) {
      _eyedropperActive = false;
      _fillToolActive = false;
    }
    notifyListeners();
  }

  /// Updates flood-fill color tolerance (`0.0..0.8`).
  void setFillTolerance(double tolerance) {
    final double clamped = tolerance.clamp(0.0, 0.8);
    if (_fillTolerance == clamped) {
      return;
    }
    _fillTolerance = clamped;
    notifyListeners();
  }

  /// Sets the active mirror / symmetry drawing mode.
  void setSymmetryMode(SymmetryMode mode) {
    if (_symmetryMode == mode) {
      return;
    }
    _symmetryMode = mode;
    notifyListeners();
  }

  /// Sets the number of radial axes (`4`, `6`, `8`) for radial symmetry.
  void setRadialAxes(int axes) {
    final int clamped = axes.clamp(2, 12);
    if (_radialAxes == clamped) {
      return;
    }
    _radialAxes = clamped;
    notifyListeners();
  }

  /// Selects a new ink color.
  ///
  /// When [addToRecent] is `true`, updates [recentColors] immediately.
  /// If the active tool is [BrushType.eraser], switches back to [BrushType.pen]
  /// when [switchFromEraser] is `true` for smooth drawing ergonomics.
  void selectColor(
    Color newColor, {
    bool addToRecent = false,
    bool switchFromEraser = false,
  }) {
    final Color opaqueColor = Color(newColor.toARGB32() | 0xFF000000);
    bool changed = false;

    if (_color.toARGB32() != opaqueColor.toARGB32()) {
      _color = opaqueColor;
      changed = true;
    }
    if (switchFromEraser && _brushType == BrushType.eraser) {
      _brushType = BrushType.pen;
      changed = true;
    }
    if (addToRecent && _insertRecentColor(opaqueColor)) {
      changed = true;
    }

    if (changed) {
      notifyListeners();
    }
  }

  /// Records [usedColor] at the front of [recentColors] (e.g., when a stroke is
  /// drawn or confirmed from the color picker).
  void recordUsedColor(Color usedColor) {
    final Color opaqueColor = Color(usedColor.toARGB32() | 0xFF000000);
    if (_insertRecentColor(opaqueColor)) {
      notifyListeners();
    }
  }

  /// Toggles stylus-only palm rejection mode.
  void toggleStylusOnly() {
    _stylusOnly = !_stylusOnly;
    notifyListeners();
  }

  /// Sets stylus-only palm rejection mode explicitly.
  void setStylusOnly(bool value) {
    if (_stylusOnly == value) {
      return;
    }
    _stylusOnly = value;
    notifyListeners();
  }

  bool _insertRecentColor(Color color) {
    final int targetArgb = color.toARGB32();
    if (_recentColors.isNotEmpty && _recentColors.first.toARGB32() == targetArgb) {
      return false;
    }
    _recentColors.removeWhere((Color item) => item.toARGB32() == targetArgb);
    _recentColors.insert(0, color);
    if (_recentColors.length > maxRecentColors) {
      _recentColors.removeRange(maxRecentColors, _recentColors.length);
    }
    return true;
  }
}
