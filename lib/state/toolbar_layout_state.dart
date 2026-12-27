import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Docking position of the ergonomic tablet floating toolbar.
enum ToolbarDockEdge {
  top,
  bottom,
  left,
  right,
  floating;

  /// Whether the toolbar renders vertically along a side edge.
  bool get isVertical =>
      this == ToolbarDockEdge.left || this == ToolbarDockEdge.right;
}

/// Manages toolbar docking edge (top/bottom/left/right or free-floating),
/// drag snapping, and distraction-free Zen mode ("Pantalla limpia").
class ToolbarLayoutController extends ChangeNotifier {
  /// Creates a [ToolbarLayoutController].
  ToolbarLayoutController({
    ToolbarDockEdge initialDock = ToolbarDockEdge.top,
    Offset initialFloatingOffset = const Offset(24, 24),
    bool initialZenMode = false,
    this.snapThreshold = 72.0,
  }) : _dockEdge = initialDock,
       _floatingOffset = initialFloatingOffset,
       _isZenMode = initialZenMode;

  /// Maximum distance (in logical pixels) from a screen edge to snap-dock.
  final double snapThreshold;

  ToolbarDockEdge _dockEdge;
  Offset _floatingOffset;
  bool _isZenMode;
  bool _isDragging = false;

  /// Current docking edge or [ToolbarDockEdge.floating].
  ToolbarDockEdge get dockEdge => _dockEdge;

  /// Top-left offset used when floating or actively being dragged.
  Offset get floatingOffset => _floatingOffset;

  /// Whether distraction-free Zen mode is active (panels & toolbar collapsed).
  bool get isZenMode => _isZenMode;

  /// Whether the user is currently dragging the toolbar.
  bool get isDragging => _isDragging;

  /// Whether the toolbar should lay out vertically (`left` or `right` dock).
  bool get isVertical => !_isDragging && _dockEdge.isVertical;

  /// Toggles distraction-free Zen mode.
  void toggleZenMode() {
    setZenMode(!_isZenMode);
  }

  /// Sets Zen mode explicitly.
  void setZenMode(bool enabled) {
    if (_isZenMode == enabled) {
      return;
    }
    _isZenMode = enabled;
    notifyListeners();
  }

  /// Docks the toolbar directly to [edge].
  void dockTo(ToolbarDockEdge edge) {
    if (_dockEdge == edge && !_isDragging) {
      return;
    }
    _dockEdge = edge;
    _isDragging = false;
    notifyListeners();
  }

  /// Starts dragging the toolbar from [initialOffset].
  void beginDrag(Offset initialOffset) {
    _isDragging = true;
    _floatingOffset = initialOffset;
    notifyListeners();
  }

  /// Updates the toolbar position during a drag, clamped safely inside
  /// [viewportSize].
  void updateDrag(
    Offset delta,
    Size viewportSize, {
    Size toolbarSize = const Size(240, 48),
  }) {
    if (!_isDragging) {
      _isDragging = true;
    }
    final double maxX = (viewportSize.width - toolbarSize.width).clamp(
      0.0,
      double.infinity,
    );
    final double maxY = (viewportSize.height - toolbarSize.height).clamp(
      0.0,
      double.infinity,
    );
    _floatingOffset = Offset(
      (_floatingOffset.dx + delta.dx).clamp(0.0, maxX),
      (_floatingOffset.dy + delta.dy).clamp(0.0, maxY),
    );
    notifyListeners();
  }

  /// Completes a drag gesture at [dropCenter] within [viewportSize].
  ///
  /// Snaps to the nearest edge if within [snapThreshold], otherwise keeps the
  /// toolbar freely floating at the clamped [floatingOffset].
  ToolbarDockEdge finishDrag(Offset dropCenter, Size viewportSize) {
    _isDragging = false;

    final double distTop = dropCenter.dy;
    final double distBottom = viewportSize.height - dropCenter.dy;
    final double distLeft = dropCenter.dx;
    final double distRight = viewportSize.width - dropCenter.dx;

    final Map<ToolbarDockEdge, double> distances = <ToolbarDockEdge, double>{
      ToolbarDockEdge.top: distTop,
      ToolbarDockEdge.bottom: distBottom,
      ToolbarDockEdge.left: distLeft,
      ToolbarDockEdge.right: distRight,
    };

    ToolbarDockEdge closestEdge = ToolbarDockEdge.floating;
    double minDistance = snapThreshold;

    for (final MapEntry<ToolbarDockEdge, double> entry in distances.entries) {
      if (entry.value <= minDistance) {
        minDistance = entry.value;
        closestEdge = entry.key;
      }
    }

    _dockEdge = closestEdge;
    notifyListeners();
    return _dockEdge;
  }
}
