import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        PointerCancelEvent,
        PointerDeviceKind,
        PointerDownEvent,
        PointerEvent,
        PointerHoverEvent,
        PointerMoveEvent,
        PointerScrollEvent,
        PointerSignalEvent,
        PointerUpEvent,
        kPrimaryButton;
import 'package:flutter/widgets.dart';

import '../models/brush_type.dart';
import '../models/drawing_layer.dart';
import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../state/layer_manager.dart';
import 'committed_picture_cache.dart';
import 'drawing_controller.dart';
import 'pressure_normalizer.dart';
import 'reference_image_cache.dart';
import 'stroke_painter.dart';

/// Full-featured local drawing canvas optimized for Android tablets with
/// active styluses (Samsung S Pen and Lenovo Pen).
///
/// Input behavior:
/// - Captures [PointerDeviceKind.stylus] for ink and
///   [PointerDeviceKind.invertedStylus] for automatic erasing.
/// - Implements strict palm rejection when [stylusOnly] is `true`: single-finger
///   or palm touches never draw or pan.
/// - Supports smooth two-finger pinch-zoom and pan without smudging the canvas
///   (and without colliding with active stylus strokes).
/// - Uses dual [RepaintBoundary] layers so committed strokes stay cached while
///   the active stroke renders at full display refresh rate.
class DrawingCanvas extends StatefulWidget {
  /// Creates a [DrawingCanvas].
  const DrawingCanvas({
    super.key,
    this.controller,
    this.transformationController,
    this.layerManager,
    this.referenceImageCache,
    this.pressureNormalizer = const PressureNormalizer(),
    this.stylusOnly = true,
    this.authorId = 'local-user',
    this.brushType = BrushType.pen,
    this.strokeColor = const Color(0xFF1A1A1A),
    this.baseWidth = 3.5,
    this.opacity = 1.0,
    this.backgroundColor = const Color(0xFFFAFAFA),
    this.minScale = 0.5,
    this.maxScale = 5.0,
    this.onStrokeStarted,
    this.onStrokePointAppended,
    this.onStrokeCompleted,
    this.onStrokeCancelled,
    this.onCursorMoved,
    this.onDrawBlocked,
    this.onTwoFingerTapUndo,
    this.onThreeFingerTapRedo,
  }) : assert(baseWidth > 0.0),
       assert(opacity >= 0.0 && opacity <= 1.0),
       assert(minScale > 0.0),
       assert(maxScale >= minScale);

  /// Optional external controller managing committed and active strokes.
  final DrawingController? controller;

  /// Optional external viewport transform controller for zoom and pan.
  final TransformationController? transformationController;

  /// Optional layer manager governing z-order, visibility, lock, opacity, and
  /// template layers.
  final LayerManager? layerManager;

  /// Optional decoded image cache for imported reference image layers.
  final ReferenceImageCache? referenceImageCache;

  /// Normalizer mapping raw stylus pressure to normalized pressure and widths.
  final PressureNormalizer pressureNormalizer;

  /// When `true`, only stylus / inverted stylus input can draw (palm rejection).
  /// When `false`, single-finger touch and mouse can also draw for testing.
  final bool stylusOnly;

  /// Author identifier attached to every newly created [Stroke].
  final String authorId;

  /// Active brush tool used for new strokes (`invertedStylus` always forces
  /// [BrushType.eraser]).
  final BrushType brushType;

  /// Default ink color for non-eraser strokes.
  final Color strokeColor;

  /// Nominal stroke width in logical canvas pixels.
  final double baseWidth;

  /// Opacity applied to newly created strokes in `[0.0, 1.0]`.
  final double opacity;

  /// Solid background color rendered beneath the stroke layers.
  final Color backgroundColor;

  /// Minimum allowed viewport zoom scale.
  final double minScale;

  /// Maximum allowed viewport zoom scale.
  final double maxScale;

  /// Optional callback invoked when a new local stroke starts.
  final ValueChanged<Stroke>? onStrokeStarted;

  /// Optional callback invoked when a point is appended to the active stroke.
  final void Function(String strokeId, StrokePoint point)?
  onStrokePointAppended;

  /// Optional callback invoked whenever a stroke is completed and committed.
  final ValueChanged<Stroke>? onStrokeCompleted;

  /// Optional callback invoked when an in-progress stroke is cancelled.
  final ValueChanged<String>? onStrokeCancelled;

  /// Optional callback reporting local stylus/pointer position in scene space
  /// along with whether the pointer is currently drawing (for remote cursor
  /// presence).
  final void Function(Offset scenePosition, bool isDrawing)? onCursorMoved;

  /// Optional callback invoked when the user attempts to draw or erase on a
  /// hidden, locked, or template layer.
  final ValueChanged<LayerDrawBlockReason>? onDrawBlocked;

  /// Optional callback triggered on a quick two-finger tap (undo gesture).
  final VoidCallback? onTwoFingerTapUndo;

  /// Optional callback triggered on a quick three-finger tap (redo gesture).
  final VoidCallback? onThreeFingerTapRedo;

  @override
  State<DrawingCanvas> createState() => _DrawingCanvasState();
}

class _DrawingCanvasState extends State<DrawingCanvas> {
  static const double _minScenePointDistanceSquared = 0.25; // 0.5 logical px
  static const double _multiTapSlopPixels = 18.0;
  static const Duration _multiTapMaxDuration = Duration(milliseconds: 300);

  DrawingController? _ownedController;
  TransformationController? _ownedTransformController;
  final CommittedPictureCache _pictureCache = CommittedPictureCache();

  DrawingController get _controller => widget.controller ?? _ownedController!;
  TransformationController get _transformController =>
      widget.transformationController ?? _ownedTransformController!;

  /// Currently active drawing pointer ID, if a stroke is being recorded.
  int? _activeDrawingPointerId;

  /// Device kind of [_activeDrawingPointerId].
  PointerDeviceKind? _activeDrawingPointerKind;

  /// Last normalized pressure recorded for smoothing consecutive stylus samples.
  double? _lastNormalizedPressure;

  /// Active finger/palm (`PointerDeviceKind.touch`) contacts tracked in
  /// viewport coordinates for two-finger zoom & pan and multi-finger taps.
  final Map<int, Offset> _activeTouchPointers = <int, Offset>{};

  /// Multi-finger tap recognition state (2-finger undo / 3-finger redo).
  final Map<int, Offset> _tapInitialPositions = <int, Offset>{};
  DateTime? _tapSessionStart;
  int _maxSimultaneousTouches = 0;
  bool _tapDisqualified = false;

  /// The two pointer IDs currently driving a two-finger viewport gesture.
  List<int>? _viewportGesturePointerIds;

  /// Previous midpoint between the two viewport gesture fingers.
  Offset? _previousFocalPoint;

  /// Previous Euclidean distance between the two viewport gesture fingers.
  double? _previousSpan;

  late StrokeRenderer _strokeRenderer;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = DrawingController();
    }
    if (widget.transformationController == null) {
      _ownedTransformController = TransformationController();
    }
    _strokeRenderer = StrokeRenderer(
      pressureNormalizer: widget.pressureNormalizer,
    );
  }

  @override
  void didUpdateWidget(covariant DrawingCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller == null) {
        _ownedController?.dispose();
        _ownedController = null;
      }
      if (widget.controller == null) {
        _ownedController = DrawingController();
      }
      _resetDrawingPointer();
    }

    if (oldWidget.transformationController != widget.transformationController) {
      if (oldWidget.transformationController == null) {
        _ownedTransformController?.dispose();
        _ownedTransformController = null;
      }
      if (widget.transformationController == null) {
        _ownedTransformController = TransformationController();
      }
      _endViewportGesture();
    }

    if (oldWidget.pressureNormalizer != widget.pressureNormalizer) {
      _strokeRenderer = StrokeRenderer(
        pressureNormalizer: widget.pressureNormalizer,
      );
    }

    // If stylus-only mode is turned on while a non-stylus stroke is in flight,
    // immediately cancel it so touch/mouse cannot leave marks.
    if (!oldWidget.stylusOnly &&
        widget.stylusOnly &&
        _activeDrawingPointerKind != null &&
        !PressureNormalizer.isStylusKind(_activeDrawingPointerKind!)) {
      _controller.cancelActiveStroke();
      _resetDrawingPointer();
    }
  }

  @override
  void dispose() {
    _pictureCache.dispose();
    _ownedController?.dispose();
    _ownedTransformController?.dispose();
    super.dispose();
  }

  void _resetMultiTapSession() {
    _tapInitialPositions.clear();
    _tapSessionStart = null;
    _maxSimultaneousTouches = 0;
    _tapDisqualified = false;
  }

  void _resetDrawingPointer() {
    _activeDrawingPointerId = null;
    _activeDrawingPointerKind = null;
    _lastNormalizedPressure = null;
  }

  void _endViewportGesture() {
    _viewportGesturePointerIds = null;
    _previousFocalPoint = null;
    _previousSpan = null;
  }

  void _beginViewportGestureIfReady() {
    if (_activeDrawingPointerId != null || _activeTouchPointers.length < 2) {
      return;
    }
    final List<int> ids = _activeTouchPointers.keys.take(2).toList();
    final Offset p0 = _activeTouchPointers[ids[0]]!;
    final Offset p1 = _activeTouchPointers[ids[1]]!;
    _viewportGesturePointerIds = ids;
    _previousFocalPoint = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
    _previousSpan = (p1 - p0).distance;
  }

  bool _canPointerKindDraw(PointerDownEvent event) {
    if (PressureNormalizer.isStylusKind(event.kind)) {
      return true;
    }
    if (widget.stylusOnly) {
      return false;
    }
    if (event.kind == PointerDeviceKind.touch) {
      return true;
    }
    if (event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.trackpad ||
        event.kind == PointerDeviceKind.unknown) {
      return event.buttons == 0 || (event.buttons & kPrimaryButton) != 0;
    }
    return false;
  }

  StrokePoint _createStrokePoint(PointerEvent event) {
    final Offset scenePosition = _transformController.toScene(
      event.localPosition,
    );
    final double normalizedPressure = widget.pressureNormalizer
        .normalizeFromEvent(
          event,
          previousPressure: _lastNormalizedPressure,
        );
    _lastNormalizedPressure = normalizedPressure;

    final double tilt = event.tilt.isFinite ? event.tilt : 0.0;
    return StrokePoint(
      x: scenePosition.dx,
      y: scenePosition.dy,
      pressure: normalizedPressure,
      tilt: tilt,
      timestamp: DateTime.now().microsecondsSinceEpoch,
    );
  }

  void _startDrawingWithEvent(PointerDownEvent event) {
    final LayerManager? manager = widget.layerManager;
    if (manager != null) {
      final LayerDrawBlockReason? reason = manager.activeLayerBlockReason;
      if (reason != null) {
        widget.onDrawBlocked?.call(reason);
        return;
      }
    }

    _endViewportGesture();
    _activeDrawingPointerId = event.pointer;
    _activeDrawingPointerKind = event.kind;
    _lastNormalizedPressure = null;

    final bool isInvertedEraser =
        event.kind == PointerDeviceKind.invertedStylus;
    final BrushType activeBrush = isInvertedEraser
        ? BrushType.eraser
        : widget.brushType;
    final bool isEraser = activeBrush == BrushType.eraser;
    final StrokePoint initialPoint = _createStrokePoint(event);
    _controller.startStroke(
      authorId: widget.authorId,
      layerId: manager?.activeLayerId ?? DrawingLayer.defaultLayerId,
      color: widget.strokeColor,
      baseWidth: widget.baseWidth,
      brushType: activeBrush,
      isEraser: isEraser,
      opacity: isEraser ? 1.0 : widget.opacity,
      initialPoint: initialPoint,
    );

    final Stroke? started = _controller.activeStroke;
    if (started != null) {
      widget.onStrokeStarted?.call(started);
    }
    widget.onCursorMoved?.call(initialPoint.offset, true);
  }

  void _handlePointerDown(PointerDownEvent event) {
    final bool isStylus = PressureNormalizer.isStylusKind(event.kind);

    if (isStylus) {
      // Stylus activity always disqualifies any touch multi-tap gesture.
      _tapDisqualified = true;
      // Stylus always has top priority: if a non-stylus stroke was somehow
      // active, discard it; otherwise start a stylus stroke immediately.
      if (_activeDrawingPointerId != null &&
          _activeDrawingPointerKind != null &&
          !PressureNormalizer.isStylusKind(_activeDrawingPointerKind!)) {
        final String? cancelledId = _controller.activeStrokeState?.id;
        _controller.cancelActiveStroke();
        _resetDrawingPointer();
        if (cancelledId != null) {
          widget.onStrokeCancelled?.call(cancelledId);
        }
      }
      if (_activeDrawingPointerId == null) {
        _startDrawingWithEvent(event);
      }
      return;
    }

    if (event.kind == PointerDeviceKind.touch) {
      _activeTouchPointers[event.pointer] = event.localPosition;

      // Track multi-finger tap candidate (2-finger undo / 3-finger redo).
      if (_activeDrawingPointerId != null &&
          _activeDrawingPointerKind != PointerDeviceKind.touch) {
        _tapDisqualified = true;
      } else {
        if (_activeTouchPointers.length == 1) {
          _tapSessionStart = DateTime.now();
          _tapInitialPositions
            ..clear()
            ..[event.pointer] = event.localPosition;
          _maxSimultaneousTouches = 1;
          _tapDisqualified = false;
        } else {
          _tapInitialPositions[event.pointer] = event.localPosition;
          if (_activeTouchPointers.length > _maxSimultaneousTouches) {
            _maxSimultaneousTouches = _activeTouchPointers.length;
          }
          if (_activeTouchPointers.length > 3) {
            _tapDisqualified = true;
          }
        }
      }

      // Strict palm rejection: when stylusOnly is enabled, touches NEVER draw.
      if (widget.stylusOnly) {
        if (_activeTouchPointers.length == 2 &&
            _activeDrawingPointerId == null) {
          _beginViewportGestureIfReady();
        }
        return;
      }

      // Non-stylus-only mode: 1 finger draws, 2+ fingers cancel any tentative
      // touch stroke and smoothly zoom/pan or recognize multi-finger tap.
      if (_activeTouchPointers.length == 1 && _activeDrawingPointerId == null) {
        _startDrawingWithEvent(event);
      } else if (_activeTouchPointers.length >= 2) {
        if (_activeDrawingPointerKind == PointerDeviceKind.touch) {
          final String? cancelledId = _controller.activeStrokeState?.id;
          _controller.cancelActiveStroke();
          _resetDrawingPointer();
          if (cancelledId != null) {
            widget.onStrokeCancelled?.call(cancelledId);
          }
        }
        if (_viewportGesturePointerIds == null) {
          _beginViewportGestureIfReady();
        }
      }
      return;
    }

    // Mouse / trackpad fallback when stylusOnly is disabled.
    if (_activeDrawingPointerId == null && _canPointerKindDraw(event)) {
      _startDrawingWithEvent(event);
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer == _activeDrawingPointerId) {
      final ActiveStrokeState? active = _controller.activeStrokeState;
      if (active == null) {
        return;
      }
      final Offset nextScenePos = _transformController.toScene(
        event.localPosition,
      );
      final Offset prevScenePos = active.lastPoint.offset;
      if ((nextScenePos - prevScenePos).distanceSquared <
          _minScenePointDistanceSquared) {
        return;
      }
      final StrokePoint nextPoint = _createStrokePoint(event);
      _controller.appendPoint(nextPoint);
      widget.onStrokePointAppended?.call(active.id, nextPoint);
      widget.onCursorMoved?.call(nextPoint.offset, true);
      return;
    }

    if (event.kind == PointerDeviceKind.touch &&
        _activeTouchPointers.containsKey(event.pointer)) {
      _activeTouchPointers[event.pointer] = event.localPosition;

      // Disqualify multi-finger tap if any finger moves beyond slop (pan/zoom).
      final Offset? initialPos = _tapInitialPositions[event.pointer];
      if (initialPos != null &&
          (event.localPosition - initialPos).distance > _multiTapSlopPixels) {
        _tapDisqualified = true;
      }

      // Never pan/zoom while a stylus stroke is actively drawing (palm resting).
      if (_activeDrawingPointerId != null) {
        return;
      }

      if (_viewportGesturePointerIds == null &&
          _activeTouchPointers.length >= 2) {
        _beginViewportGestureIfReady();
        return;
      }

      final List<int>? ids = _viewportGesturePointerIds;
      if (ids == null || ids.length < 2) {
        return;
      }
      final Offset? p0 = _activeTouchPointers[ids[0]];
      final Offset? p1 = _activeTouchPointers[ids[1]];
      if (p0 == null || p1 == null) {
        _endViewportGesture();
        return;
      }

      final Offset newFocal = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      final double newSpan = (p1 - p0).distance;
      final Offset? prevFocal = _previousFocalPoint;
      final double? prevSpan = _previousSpan;

      if (prevFocal != null && prevSpan != null) {
        final double rawScaleFactor = (prevSpan > 1.0 && newSpan > 1.0)
            ? (newSpan / prevSpan)
            : 1.0;
        _applyViewportDelta(
          previousFocal: prevFocal,
          currentFocal: newFocal,
          scaleFactor: rawScaleFactor,
        );
      }

      _previousFocalPoint = newFocal;
      _previousSpan = newSpan;
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer == _activeDrawingPointerId) {
      final ActiveStrokeState? active = _controller.activeStrokeState;
      if (active != null) {
        final Offset endScenePos = _transformController.toScene(
          event.localPosition,
        );
        if ((endScenePos - active.lastPoint.offset).distanceSquared >=
            _minScenePointDistanceSquared) {
          final StrokePoint endPoint = _createStrokePoint(event);
          _controller.appendPoint(endPoint);
          widget.onStrokePointAppended?.call(active.id, endPoint);
        }
        widget.onCursorMoved?.call(endScenePos, false);
      }
      final Stroke? committed = _controller.endStroke();
      _resetDrawingPointer();
      if (committed != null) {
        widget.onStrokeCompleted?.call(committed);
      }
    }

    if (_activeTouchPointers.remove(event.pointer) != null) {
      if (_activeTouchPointers.length < 2) {
        _endViewportGesture();
      } else if (_viewportGesturePointerIds != null &&
          _viewportGesturePointerIds!.contains(event.pointer)) {
        _endViewportGesture();
        _beginViewportGestureIfReady();
      }

      // Evaluate 2-finger tap (undo) and 3-finger tap (redo) once all fingers lift.
      if (_activeTouchPointers.isEmpty) {
        final DateTime? startedAt = _tapSessionStart;
        final bool withinDuration =
            startedAt != null &&
            DateTime.now().difference(startedAt) <= _multiTapMaxDuration;
        if (!_tapDisqualified && withinDuration) {
          if (_maxSimultaneousTouches == 2) {
            widget.onTwoFingerTapUndo?.call();
          } else if (_maxSimultaneousTouches == 3) {
            widget.onThreeFingerTapRedo?.call();
          }
        }
        _resetMultiTapSession();
      }
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    // Discard cancelled strokes (e.g., OS-level palm rejection cancelling an
    // accidental palm contact).
    if (event.pointer == _activeDrawingPointerId) {
      final String? cancelledId = _controller.activeStrokeState?.id;
      _controller.cancelActiveStroke();
      _resetDrawingPointer();
      if (cancelledId != null) {
        widget.onStrokeCancelled?.call(cancelledId);
      }
    }

    if (_activeTouchPointers.remove(event.pointer) != null) {
      _tapDisqualified = true;
      if (_activeTouchPointers.isEmpty) {
        _resetMultiTapSession();
      }
      if (_activeTouchPointers.length < 2) {
        _endViewportGesture();
      } else if (_viewportGesturePointerIds != null &&
          _viewportGesturePointerIds!.contains(event.pointer)) {
        _endViewportGesture();
        _beginViewportGestureIfReady();
      }
    }
  }

  void _handlePointerHover(PointerHoverEvent event) {
    if (widget.onCursorMoved == null) {
      return;
    }
    if (widget.stylusOnly && !PressureNormalizer.isStylusKind(event.kind)) {
      return;
    }
    final Offset scenePos = _transformController.toScene(event.localPosition);
    widget.onCursorMoved?.call(scenePos, false);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && _activeDrawingPointerId == null) {
      final double scaleFactor = math.exp(-event.scrollDelta.dy / 300.0);
      _applyViewportDelta(
        previousFocal: event.localPosition,
        currentFocal: event.localPosition,
        scaleFactor: scaleFactor,
      );
    }
  }

  void _applyViewportDelta({
    required Offset previousFocal,
    required Offset currentFocal,
    required double scaleFactor,
  }) {
    final Matrix4 currentMatrix = _transformController.value;
    final double currentScale = currentMatrix.getMaxScaleOnAxis();
    final double targetScale = (currentScale * scaleFactor).clamp(
      widget.minScale,
      widget.maxScale,
    );
    final double appliedScale = targetScale / currentScale;

    // Compose: T(currentFocal) * S(appliedScale) * T(-previousFocal) * currentMatrix
    final Matrix4 delta = Matrix4.identity()
      ..translateByDouble(currentFocal.dx, currentFocal.dy, 0.0, 1.0)
      ..scaleByDouble(appliedScale, appliedScale, 1.0, 1.0)
      ..translateByDouble(-previousFocal.dx, -previousFocal.dy, 0.0, 1.0);

    _transformController.value = delta.multiplied(currentMatrix);
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: widget.backgroundColor,
      child: ClipRect(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _handlePointerDown,
          onPointerMove: _handlePointerMove,
          onPointerHover: _handlePointerHover,
          onPointerUp: _handlePointerUp,
          onPointerCancel: _handlePointerCancel,
          onPointerSignal: _handlePointerSignal,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              RepaintBoundary(
                child: CustomPaint(
                  isComplex: true,
                  willChange: false,
                  painter: CommittedStrokesPainter(
                    controller: _controller,
                    transformationController: _transformController,
                    layerManager: widget.layerManager,
                    referenceImageCache: widget.referenceImageCache,
                    pictureCache: _pictureCache,
                    renderer: _strokeRenderer,
                  ),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  isComplex: false,
                  willChange: true,
                  painter: ActiveStrokePainter(
                    controller: _controller,
                    backgroundColor: widget.backgroundColor,
                    transformationController: _transformController,
                    layerManager: widget.layerManager,
                    renderer: _strokeRenderer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
