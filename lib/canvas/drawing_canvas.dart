import 'dart:async' show Timer;
import 'dart:math' as math;
import 'dart:typed_data' show ByteData, Uint8List;
import 'dart:ui' as ui;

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
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';

import '../models/brush_type.dart';
import '../models/canvas_template.dart';
import '../models/drawing_layer.dart';
import '../models/fill_operation.dart';
import '../models/layer_blend_mode.dart';
import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../models/stroke_transform.dart';
import '../models/symmetry_mode.dart';
import '../state/layer_manager.dart';
import 'committed_picture_cache.dart';
import 'drawing_controller.dart';
import 'fill_image_cache.dart';
import 'flood_fill.dart';
import 'lasso_selection.dart';
import 'pressure_normalizer.dart';
import 'quick_shape_detector.dart';
import 'reference_image_cache.dart';
import 'stroke_painter.dart';
import 'stroke_stabilizer.dart';
import 'symmetry_engine.dart';
import 'template_renderer.dart';
import 'viewport_math.dart';

/// Full-featured local drawing canvas optimized for Android tablets with
/// active styluses (Samsung S Pen and Lenovo Pen).
///
/// Supports:
/// - `PointerDeviceKind.stylus` ink and `invertedStylus` automatic erasing.
/// - Strict palm rejection when [stylusOnly] is `true`.
/// - Real-time StreamLine stabilization ([stabilization] `0.0..1.0`).
/// - QuickShape hold-to-snap geometric recognition (line, circle/oval,
///   rectangle, triangle) when [quickShapeEnabled] is `true`.
/// - On-demand pixel eyedropper sampling when [eyedropperActive] is `true`
///   (immediately disposing the captured [ui.Image]).
/// - Simultaneous two-finger pan, zoom, and free 360° rotation without
///   interfering with stylus drawing or 2-finger undo / 3-finger redo taps.
class DrawingCanvas extends StatefulWidget {
  /// Creates a [DrawingCanvas].
  const DrawingCanvas({
    super.key,
    this.controller,
    this.transformationController,
    this.layerManager,
    this.selectionController,
    this.referenceImageCache,
    this.fillImageCache,
    this.pressureNormalizer = const PressureNormalizer(),
    this.stylusOnly = true,
    this.authorId = 'local-user',
    this.brushType = BrushType.pen,
    this.strokeColor = const Color(0xFF1A1A1A),
    this.baseWidth = 3.5,
    this.opacity = 1.0,
    this.stabilization = 0.0,
    this.quickShapeEnabled = true,
    this.quickShapeHoldDuration = const Duration(milliseconds: 450),
    this.eyedropperActive = false,
    this.fillToolActive = false,
    this.lassoToolActive = false,
    this.fillTolerance = 0.18,
    this.symmetryMode = SymmetryMode.off,
    this.radialAxes = 6,
    this.backgroundColor = const Color(0xFFFAFAFA),
    this.minScale = 0.5,
    this.maxScale = 5.0,
    this.onStrokeStarted,
    this.onStrokePointAppended,
    this.onStrokeCompleted,
    this.onStrokeCancelled,
    this.onFillCompleted,
    this.onQuickShapeSnapped,
    this.onColorPicked,
    this.onCursorMoved,
    this.onDrawBlocked,
    this.onTwoFingerTapUndo,
    this.onThreeFingerTapRedo,
  }) : assert(baseWidth > 0.0),
       assert(opacity >= 0.0 && opacity <= 1.0),
       assert(stabilization >= 0.0 && stabilization <= 1.0),
       assert(minScale > 0.0),
       assert(maxScale >= minScale);

  /// Optional external controller managing committed and active strokes.
  final DrawingController? controller;

  /// Optional external viewport transform controller for zoom, pan, and rotation.
  final TransformationController? transformationController;

  /// Optional layer manager governing z-order, visibility, lock, opacity, and
  /// template layers.
  final LayerManager? layerManager;

  /// Optional external controller managing freehand lasso selection and live
  /// transform preview.
  final LassoSelectionController? selectionController;

  /// Optional decoded image cache for imported reference image layers.
  final ReferenceImageCache? referenceImageCache;

  /// Optional decoded texture cache for flood-fill operations.
  final FillImageCache? fillImageCache;

  /// Normalizer mapping raw stylus pressure to normalized pressure and widths.
  final PressureNormalizer pressureNormalizer;

  /// When `true`, only stylus / inverted stylus input can draw (palm rejection).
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

  /// Real-time StreamLine stabilization strength (`0.0` = off, `1.0` = max).
  final double stabilization;

  /// Whether holding the stylus still at the end of a stroke snaps recognized
  /// shapes via [QuickShapeDetector].
  final bool quickShapeEnabled;

  /// Stillness duration before QuickShape triggers (default 450 ms).
  final Duration quickShapeHoldDuration;

  /// When `true`, pointer taps/drags sample exact visible canvas pixel colors
  /// instead of drawing strokes.
  final bool eyedropperActive;

  /// When `true`, pointer taps execute a fast scanline flood fill off the UI
  /// isolate instead of drawing freehand strokes.
  final bool fillToolActive;

  /// When `true`, pointer input draws a freehand lasso contour or drags the
  /// active selection transform box handles (move, scale, rotate).
  final bool lassoToolActive;

  /// Color tolerance (`0.0..1.0`) for flood-fill operations.
  final double fillTolerance;

  /// Mirror / radial symmetry drawing mode.
  final SymmetryMode symmetryMode;

  /// Axis count when [symmetryMode] is [SymmetryMode.radial].
  final int radialAxes;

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

  /// Optional callback invoked after a flood-fill operation completes.
  final ValueChanged<FillOperation>? onFillCompleted;

  /// Optional callback fired when QuickShape snaps the active stroke.
  final ValueChanged<QuickShapeType>? onQuickShapeSnapped;

  /// Optional callback invoked when the eyedropper finishes sampling a color.
  final ValueChanged<Color>? onColorPicked;

  /// Optional callback reporting local stylus/pointer position in scene space.
  final void Function(Offset scenePosition, bool isDrawing)? onCursorMoved;

  /// Optional callback invoked when drawing on a hidden/locked/template layer.
  final ValueChanged<LayerDrawBlockReason>? onDrawBlocked;

  /// Optional callback triggered on a quick two-finger tap (undo gesture).
  final VoidCallback? onTwoFingerTapUndo;

  /// Optional callback triggered on a quick three-finger tap (redo gesture).
  final VoidCallback? onThreeFingerTapRedo;

  @override
  State<DrawingCanvas> createState() => _DrawingCanvasState();
}

class _DrawingCanvasState extends State<DrawingCanvas>
    with SingleTickerProviderStateMixin {
  static const double _minScenePointDistanceSquared = 0.25; // 0.5 logical px
  static const double _multiTapSlopPixels = 18.0;
  static const Duration _multiTapMaxDuration = Duration(milliseconds: 300);
  static const double _quickShapeHoldSlopPixels = 8.0;
  static const double _rotationActivationRadians = 0.07; // ~4° deadzone

  final GlobalKey _captureBoundaryKey = GlobalKey();
  final CommittedPictureCache _pictureCache = CommittedPictureCache();

  DrawingController? _ownedController;
  TransformationController? _ownedTransformController;
  FillImageCache? _ownedFillCache;
  LassoSelectionController? _ownedSelectionController;

  late final AnimationController _marchingAntsController;

  DrawingController get _controller => widget.controller ?? _ownedController!;
  TransformationController get _transformController =>
      widget.transformationController ?? _ownedTransformController!;
  FillImageCache get _fillCache => widget.fillImageCache ?? _ownedFillCache!;
  LassoSelectionController get _selectionController =>
      widget.selectionController ?? _ownedSelectionController!;

  bool _fillBusy = false;

  // Lasso / Transform box interactive pointer tracking
  int? _lassoPointerId;
  TransformHandleHit _activeTransformHandle = TransformHandleHit.none;
  Offset? _transformStartScene;
  StrokeTransform? _transformStartValue;
  double? _scaleStartDistance;
  double? _rotateStartAngle;

  int? _activeDrawingPointerId;
  PointerDeviceKind? _activeDrawingPointerKind;
  double? _lastNormalizedPressure;

  late StrokeStabilizer _stabilizer;
  late StrokeRenderer _strokeRenderer;

  // QuickShape hold-to-snap state
  Timer? _quickShapeTimer;
  Offset? _quickShapeHoldAnchor;
  bool _quickShapeSnapped = false;

  // Eyedropper sampling state (single capture -> immediate ui.Image.dispose)
  int? _eyedropperPointerId;
  Uint8List? _eyedropperRgbaBuffer;
  int _eyedropperBufferWidth = 0;
  int _eyedropperBufferHeight = 0;
  Offset? _eyedropperLoupePosition;
  Color? _eyedropperSampledColor;

  // Multi-touch viewport gesture (pan + zoom + free rotation) & tap tracking
  final Map<int, Offset> _activeTouchPointers = <int, Offset>{};
  List<int>? _viewportGesturePointerIds;
  Offset? _previousFocalPoint;
  double? _previousSpan;
  double? _previousAngle;
  double _accumulatedRotation = 0.0;
  bool _rotationEngaged = false;

  final Map<int, Offset> _tapInitialPositions = <int, Offset>{};
  DateTime? _tapSessionStart;
  int _maxSimultaneousTouches = 0;
  bool _tapDisqualified = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = DrawingController();
    }
    if (widget.transformationController == null) {
      _ownedTransformController = TransformationController();
    }
    if (widget.fillImageCache == null) {
      _ownedFillCache = FillImageCache();
    }
    if (widget.selectionController == null) {
      _ownedSelectionController = LassoSelectionController();
    }
    _marchingAntsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );
    _selectionController.addListener(_syncMarchingAntsTicker);
    _syncMarchingAntsTicker();
    _stabilizer = StrokeStabilizer(stabilization: widget.stabilization);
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

    if (oldWidget.stabilization != widget.stabilization) {
      _stabilizer.stabilization = widget.stabilization;
    }

    if (oldWidget.selectionController != widget.selectionController) {
      (oldWidget.selectionController ?? _ownedSelectionController)
          ?.removeListener(_syncMarchingAntsTicker);
      if (oldWidget.selectionController == null) {
        _ownedSelectionController?.dispose();
        _ownedSelectionController = null;
      }
      if (widget.selectionController == null) {
        _ownedSelectionController = LassoSelectionController();
      }
      _selectionController.addListener(_syncMarchingAntsTicker);
      _syncMarchingAntsTicker();
      _resetLassoPointer();
    }

    if (oldWidget.eyedropperActive && !widget.eyedropperActive) {
      _clearEyedropperState();
    }

    if (oldWidget.lassoToolActive && !widget.lassoToolActive) {
      _resetLassoPointer();
    }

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
    _cancelQuickShapeTimer();
    _selectionController.removeListener(_syncMarchingAntsTicker);
    _marchingAntsController.dispose();
    _pictureCache.dispose();
    _ownedSelectionController?.dispose();
    _ownedFillCache?.dispose();
    _ownedController?.dispose();
    _ownedTransformController?.dispose();
    super.dispose();
  }

  void _syncMarchingAntsTicker() {
    if (_selectionController.isActive) {
      if (!_marchingAntsController.isAnimating) {
        _marchingAntsController.repeat();
      }
    } else if (_marchingAntsController.isAnimating) {
      _marchingAntsController.stop();
    }
  }

  void _resetLassoPointer() {
    _lassoPointerId = null;
    _activeTransformHandle = TransformHandleHit.none;
    _transformStartScene = null;
    _transformStartValue = null;
    _scaleStartDistance = null;
    _rotateStartAngle = null;
  }

  void _cancelQuickShapeTimer() {
    _quickShapeTimer?.cancel();
    _quickShapeTimer = null;
    _quickShapeHoldAnchor = null;
  }

  void _resetDrawingPointer() {
    _cancelQuickShapeTimer();
    _activeDrawingPointerId = null;
    _activeDrawingPointerKind = null;
    _lastNormalizedPressure = null;
    _quickShapeSnapped = false;
    _stabilizer.reset();
  }

  void _clearEyedropperState() {
    final bool hadOverlay = _eyedropperLoupePosition != null;
    _eyedropperPointerId = null;
    _eyedropperRgbaBuffer = null;
    _eyedropperBufferWidth = 0;
    _eyedropperBufferHeight = 0;
    _eyedropperLoupePosition = null;
    _eyedropperSampledColor = null;
    if (hadOverlay && mounted) {
      setState(() {});
    }
  }

  void _resetMultiTapSession() {
    _tapInitialPositions.clear();
    _tapSessionStart = null;
    _maxSimultaneousTouches = 0;
    _tapDisqualified = false;
  }

  void _endViewportGesture() {
    _viewportGesturePointerIds = null;
    _previousFocalPoint = null;
    _previousSpan = null;
    _previousAngle = null;
    _accumulatedRotation = 0.0;
    _rotationEngaged = false;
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
    _previousAngle = math.atan2(p1.dy - p0.dy, p1.dx - p0.dx);
    _accumulatedRotation = 0.0;
    _rotationEngaged = false;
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

  StrokePoint _createStrokePoint(
    PointerEvent event, {
    required Offset scenePosition,
  }) {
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

  void _scheduleQuickShapeCheck(Offset localPosition) {
    if (!widget.quickShapeEnabled || _quickShapeSnapped) {
      return;
    }
    final ActiveStrokeState? active = _controller.activeStrokeState;
    if (active == null || active.isEraser) {
      return;
    }
    _quickShapeHoldAnchor = localPosition;
    _quickShapeTimer?.cancel();
    _quickShapeTimer = Timer(
      widget.quickShapeHoldDuration,
      _evaluateQuickShape,
    );
  }

  void _evaluateQuickShape() {
    _quickShapeTimer = null;
    if (!mounted || _quickShapeSnapped || _activeDrawingPointerId == null) {
      return;
    }
    final ActiveStrokeState? active = _controller.activeStrokeState;
    if (active == null || active.isEraser) {
      return;
    }

    final QuickShapeResult? detected = QuickShapeDetector.detect(active.points);
    if (detected == null) {
      return;
    }

    _quickShapeSnapped = true;
    _controller.replaceActiveStrokePoints(detected.points);
    HapticFeedback.selectionClick();
    widget.onQuickShapeSnapped?.call(detected.type);
  }

  Future<void> _beginEyedropperSampling(PointerDownEvent event) async {
    _eyedropperPointerId = event.pointer;
    _eyedropperLoupePosition = event.localPosition;
    _eyedropperSampledColor = widget.backgroundColor;
    if (mounted) {
      setState(() {});
    }

    final RenderRepaintBoundary? boundary =
        _captureBoundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize) {
      return;
    }

    ui.Image? snapshot;
    try {
      snapshot = await boundary.toImage(pixelRatio: 1.0);
      final ByteData? byteData = await snapshot.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null || !mounted || _eyedropperPointerId != event.pointer) {
        return;
      }
      _eyedropperRgbaBuffer = byteData.buffer.asUint8List();
      _eyedropperBufferWidth = snapshot.width;
      _eyedropperBufferHeight = snapshot.height;
      _sampleEyedropperAt(_eyedropperLoupePosition ?? event.localPosition);
    } catch (_) {
      // Fall back safely to background color if boundary capture is unavailable.
    } finally {
      snapshot?.dispose();
    }
  }

  void _sampleEyedropperAt(Offset localPosition) {
    final Uint8List? buffer = _eyedropperRgbaBuffer;
    Color sampled = widget.backgroundColor;
    if (buffer != null &&
        _eyedropperBufferWidth > 0 &&
        _eyedropperBufferHeight > 0) {
      final int px = localPosition.dx.round().clamp(
        0,
        _eyedropperBufferWidth - 1,
      );
      final int py = localPosition.dy.round().clamp(
        0,
        _eyedropperBufferHeight - 1,
      );
      final int offset = ((py * _eyedropperBufferWidth) + px) * 4;
      if (offset + 3 < buffer.length) {
        final int r = buffer[offset];
        final int g = buffer[offset + 1];
        final int b = buffer[offset + 2];
        sampled = Color.fromARGB(255, r, g, b);
      }
    }

    setState(() {
      _eyedropperLoupePosition = localPosition;
      _eyedropperSampledColor = sampled;
    });
  }

  void _startDrawingWithEvent(PointerDownEvent event) {
    final LayerManager? manager = widget.layerManager;
    if (manager != null) {
      final LayerDrawBlockReason? reason = manager.blockReasonForAuthor(
        widget.authorId,
      );
      if (reason != null) {
        widget.onDrawBlocked?.call(reason);
        return;
      }
    }

    _endViewportGesture();
    _cancelQuickShapeTimer();
    _activeDrawingPointerId = event.pointer;
    _activeDrawingPointerKind = event.kind;
    _lastNormalizedPressure = null;
    _quickShapeSnapped = false;

    final bool isInvertedEraser =
        event.kind == PointerDeviceKind.invertedStylus;
    final BrushType activeBrush = isInvertedEraser
        ? BrushType.eraser
        : widget.brushType;
    final bool isEraser = activeBrush == BrushType.eraser;

    final Offset rawScenePos = _transformController.toScene(
      event.localPosition,
    );
    final Offset initialScenePos = _stabilizer.start(rawScenePos);
    final StrokePoint initialPoint = _createStrokePoint(
      event,
      scenePosition: initialScenePos,
    );

    final bool isAlphaLocked = manager?.activeLayer.alphaLock ?? false;
    _controller.startStroke(
      authorId: widget.authorId,
      layerId: manager?.activeLayerId ?? DrawingLayer.defaultLayerId,
      color: widget.strokeColor,
      baseWidth: widget.baseWidth,
      brushType: activeBrush,
      isEraser: isEraser,
      opacity: isEraser ? 1.0 : widget.opacity,
      clipToAlpha: !isEraser && isAlphaLocked,
      initialPoint: initialPoint,
    );

    final Stroke? started = _controller.activeStroke;
    if (started != null) {
      widget.onStrokeStarted?.call(started);
    }
    widget.onCursorMoved?.call(initialPoint.offset, true);

    if (!isEraser) {
      _scheduleQuickShapeCheck(event.localPosition);
    }
  }

  Rect _computeFloodFillCanvasBounds(Size logicalSize) {
    Rect bounds = Offset.zero & logicalSize;
    for (final Stroke stroke in _controller.strokes) {
      final Rect? strokeRect = LassoGeometry.computeStrokeBounds(stroke);
      if (strokeRect != null) {
        bounds = bounds.expandToInclude(strokeRect.inflate(8.0));
      }
    }
    for (final FillOperation fill in _controller.fills) {
      final CachedFillLayer? cached = _fillCache.get(fill.id);
      if (cached != null) {
        bounds = bounds.expandToInclude(cached.sceneRect);
      }
    }
    final double maxMarginX = logicalSize.width;
    final double maxMarginY = logicalSize.height;
    return Rect.fromLTRB(
      bounds.left.clamp(-maxMarginX, 0.0),
      bounds.top.clamp(-maxMarginY, 0.0),
      bounds.right.clamp(logicalSize.width, logicalSize.width + maxMarginX),
      bounds.bottom.clamp(logicalSize.height, logicalSize.height + maxMarginY),
    );
  }

  /// Renders all currently visible layers (reference images, templates,
  /// existing fills, and committed strokes) offscreen in **pure canvas space**
  /// using the identity matrix (zero viewport rotation, zoom, or pan).
  ui.Picture _recordIdentityCanvasPicture({
    required Size logicalSize,
    required FloodFillSeedMapping mapping,
  }) {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Rect rasterBounds = ui.Rect.fromLTWH(
      0,
      0,
      mapping.rasterWidth.toDouble(),
      mapping.rasterHeight.toDouble(),
    );
    final ui.Canvas canvas = ui.Canvas(recorder, rasterBounds);

    // Map pure canvas coordinates (canvasBounds.left..right, top..bottom) into
    // raster pixels (0..rasterWidth, 0..rasterHeight) with ZERO rotation.
    canvas.scale(mapping.rasterScale, mapping.rasterScale);
    canvas.translate(-mapping.canvasBounds.left, -mapping.canvasBounds.top);

    canvas.drawRect(
      mapping.canvasBounds,
      ui.Paint()..color = widget.backgroundColor,
    );

    final LayerManager? manager = widget.layerManager;
    final List<Stroke> allStrokes = _controller.strokes;
    final List<FillOperation> allFills = _controller.fills;

    if (manager == null) {
      final bool hasEraser = allStrokes.any((Stroke s) => s.isEraser);
      if (hasEraser) {
        canvas.saveLayer(mapping.canvasBounds, ui.Paint());
      }
      for (final Stroke stroke in allStrokes) {
        _strokeRenderer.paintStroke(canvas, stroke);
      }
      if (hasEraser) {
        canvas.restore();
      }
      return recorder.endRecording();
    }

    final Map<String, List<Stroke>> strokesByLayer = <String, List<Stroke>>{};
    for (final Stroke stroke in allStrokes) {
      strokesByLayer
          .putIfAbsent(stroke.layerId, () => <Stroke>[])
          .add(stroke);
    }

    final Map<String, List<FillOperation>> fillsByLayer =
        <String, List<FillOperation>>{};
    for (final FillOperation fill in allFills) {
      fillsByLayer
          .putIfAbsent(fill.layerId, () => <FillOperation>[])
          .add(fill);
    }

    const TemplateRenderer templateRenderer = TemplateRenderer();
    for (final DrawingLayer layer in manager.layers) {
      if (!layer.isVisible || layer.opacity <= 0.0) {
        continue;
      }

      if (layer.isTemplateLayer) {
        final CanvasTemplate? template = layer.template;
        if (template == null || template.type == CanvasTemplateType.blank) {
          continue;
        }
        final ui.Image? refImage =
            (template.isReferenceImage && template.imagePath != null)
            ? widget.referenceImageCache?.getImage(template.imagePath!)
            : null;
        if (template.isReferenceImage && refImage == null) {
          continue;
        }

        final bool needsBlend = layer.blendMode != LayerBlendMode.normal;
        if (needsBlend) {
          canvas.saveLayer(
            mapping.canvasBounds,
            ui.Paint()
              ..blendMode = layer.blendMode.flutterBlendMode
              ..color = ui.Color.fromRGBO(0, 0, 0, layer.opacity),
          );
        }
        templateRenderer.paintTemplate(
          canvas: canvas,
          visibleSceneRect: mapping.canvasBounds,
          viewportSize: logicalSize,
          template: template,
          viewportScale: 1.0,
          opacity: needsBlend ? 1.0 : layer.opacity,
          referenceImage: refImage,
        );
        if (needsBlend) {
          canvas.restore();
        }
        continue;
      }

      final List<Stroke> layerStrokes =
          strokesByLayer[layer.id] ?? const <Stroke>[];
      final List<FillOperation> layerFills =
          fillsByLayer[layer.id] ?? const <FillOperation>[];
      if (layerStrokes.isEmpty && layerFills.isEmpty) {
        continue;
      }

      final bool hasEraser = layerStrokes.any((Stroke s) => s.isEraser);
      final bool hasAlphaLock = layerStrokes.any((Stroke s) => s.clipToAlpha);
      final bool hasBlend = layer.blendMode != LayerBlendMode.normal;
      final bool needsSaveLayer = hasEraser || hasAlphaLock || hasBlend;

      if (needsSaveLayer) {
        canvas.saveLayer(
          mapping.canvasBounds,
          ui.Paint()
            ..blendMode = layer.blendMode.flutterBlendMode
            ..color = ui.Color.fromRGBO(0, 0, 0, layer.opacity),
        );
      }

      final double bakedOpacity = needsSaveLayer ? 1.0 : layer.opacity;
      int si = 0;
      int fi = 0;
      while (si < layerStrokes.length || fi < layerFills.length) {
        final bool takeStroke =
            fi >= layerFills.length ||
            (si < layerStrokes.length &&
                layerStrokes[si].timestamp <= layerFills[fi].timestamp);
        if (takeStroke) {
          _strokeRenderer.paintStroke(
            canvas,
            layerStrokes[si++],
            layerOpacity: bakedOpacity,
          );
        } else {
          final FillOperation fill = layerFills[fi++];
          final CachedFillLayer? cached = _fillCache.get(fill.id);
          if (cached != null) {
            final ui.Rect src = ui.Rect.fromLTWH(
              0,
              0,
              cached.image.width.toDouble(),
              cached.image.height.toDouble(),
            );
            canvas.drawImageRect(
              cached.image,
              src,
              cached.sceneRect,
              ui.Paint()
                ..color = ui.Color.fromRGBO(
                  0,
                  0,
                  0,
                  (fill.opacity * bakedOpacity).clamp(0.0, 1.0),
                )
                ..filterQuality = ui.FilterQuality.medium,
            );
          }
        }
      }

      if (needsSaveLayer) {
        canvas.restore();
      }
    }

    return recorder.endRecording();
  }

  Future<void> _performFloodFillAt(PointerDownEvent event) async {
    if (_fillBusy) {
      return;
    }
    final LayerManager? manager = widget.layerManager;
    if (manager != null) {
      final LayerDrawBlockReason? reason = manager.blockReasonForAuthor(
        widget.authorId,
      );
      if (reason != null) {
        widget.onDrawBlocked?.call(reason);
        return;
      }
    }

    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.isEmpty) {
      return;
    }

    final Size logicalSize = box.size;
    final Rect canvasBounds = _computeFloodFillCanvasBounds(logicalSize);
    final FloodFillSeedMapping? mapping =
        FloodFillCoordinateMapper.mapScreenPointToSeed(
          screenPoint: event.localPosition,
          viewportMatrix: _transformController.value,
          canvasBounds: canvasBounds,
        );
    if (mapping == null) {
      return;
    }

    _fillBusy = true;
    ui.Picture? identityPicture;
    ui.Image? snapshot;
    try {
      // Rasterize the reference strictly in unrotated, unzoomed canvas space
      // (identity viewport matrix) so fills always align with strokes & images
      // regardless of current canvas rotation, zoom, or pan.
      identityPicture = _recordIdentityCanvasPicture(
        logicalSize: logicalSize,
        mapping: mapping,
      );
      snapshot = await identityPicture.toImage(
        mapping.rasterWidth,
        mapping.rasterHeight,
      );
      final ByteData? byteData = await snapshot.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      snapshot.dispose();
      snapshot = null;
      identityPicture.dispose();
      identityPicture = null;

      if (byteData == null || !mounted) {
        return;
      }

      final Color fillColor = Color(widget.strokeColor.toARGB32() | 0xFF000000);
      final FloodFillOutput? output = await runFloodFillInIsolate(
        FloodFillRequest(
          referenceRgba: Uint8List.fromList(byteData.buffer.asUint8List()),
          width: mapping.rasterWidth,
          height: mapping.rasterHeight,
          seedX: mapping.seedX,
          seedY: mapping.seedY,
          fillArgb: fillColor.toARGB32(),
          tolerance: widget.fillTolerance,
          dilatePixels: 1,
        ),
      );

      if (output == null || !output.isNotEmpty || !mounted) {
        return;
      }

      final FillOperation fillOp = FillOperation(
        id: FillOperation.generateId(),
        layerId: manager?.activeLayerId ?? DrawingLayer.defaultLayerId,
        authorId: widget.authorId,
        x: mapping.canvasPoint.dx,
        y: mapping.canvasPoint.dy,
        color: fillColor,
        tolerance: widget.fillTolerance,
        opacity: widget.opacity,
        timestamp: DateTime.now().microsecondsSinceEpoch,
      );

      await _fillCache.putFromOutput(
        fillId: fillOp.id,
        output: output,
        pixelToSceneScale: mapping.pixelToCanvasScale,
        sceneOrigin: mapping.canvasOrigin,
      );

      if (!mounted) {
        return;
      }
      _controller.addFill(fillOp);
      widget.onFillCompleted?.call(fillOp);
    } catch (_) {
      // Fail gracefully if offscreen capture is unavailable.
    } finally {
      snapshot?.dispose();
      identityPicture?.dispose();
      _fillBusy = false;
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    // Eyedropper mode intercepts any pointer cleanly to sample pixel color.
    if (widget.eyedropperActive) {
      if (_eyedropperPointerId == null) {
        _beginEyedropperSampling(event);
      }
      return;
    }

    // Paint bucket fill mode intercepts eligible drawing pointers cleanly.
    if (widget.fillToolActive && _canPointerKindDraw(event)) {
      _performFloodFillAt(event);
      return;
    }

    // Lasso / Transform mode intercepts eligible drawing pointers cleanly while
    // preserving two-finger touch zoom/pan/rotation and 2/3-finger undo/redo.
    if (widget.lassoToolActive && _canPointerKindDraw(event)) {
      final bool isTouch = event.kind == PointerDeviceKind.touch;
      if (isTouch) {
        _activeTouchPointers[event.pointer] = event.localPosition;
        if (_activeTouchPointers.length >= 2) {
          if (_lassoPointerId != null) {
            if (_selectionController.isDrawingLasso) {
              _selectionController.clearSelection();
            }
            _resetLassoPointer();
          }
          _beginViewportGestureIfReady();
          return;
        }
      }
      _startLassoOrTransformWithEvent(event);
      return;
    }

    final bool isStylus = PressureNormalizer.isStylusKind(event.kind);

    if (isStylus) {
      _tapDisqualified = true;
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

      if (widget.stylusOnly) {
        if (_activeTouchPointers.length == 2 &&
            _activeDrawingPointerId == null) {
          _beginViewportGestureIfReady();
        }
        return;
      }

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

    if (_activeDrawingPointerId == null && _canPointerKindDraw(event)) {
      _startDrawingWithEvent(event);
    }
  }

  void _startLassoOrTransformWithEvent(PointerDownEvent event) {
    final LayerManager? manager = widget.layerManager;
    if (manager != null) {
      final LayerDrawBlockReason? reason = manager.blockReasonForAuthor(
        widget.authorId,
      );
      if (reason != null) {
        widget.onDrawBlocked?.call(reason);
        return;
      }
    }

    _endViewportGesture();
    _lassoPointerId = event.pointer;
    final Offset scenePos = _transformController.toScene(event.localPosition);
    final double viewScale = ViewportMath.extractScale(
      _transformController.value,
    ).clamp(0.25, 10.0);

    if (_selectionController.hasSelection) {
      final Rect bounds = _selectionController.originalBounds!;
      final StrokeTransform currentTransform = _selectionController.transform;
      final TransformHandleHit hit = LassoGeometry.hitTestTransformBox(
        scenePoint: scenePos,
        bounds: bounds,
        transform: currentTransform,
        handleRadius: 24.0 / viewScale,
        rotateStemLength: LassoGeometry.defaultRotateStemLength / viewScale,
      );

      if (hit != TransformHandleHit.none) {
        _activeTransformHandle = hit;
        _transformStartScene = scenePos;
        _transformStartValue = currentTransform;
        final Offset pivot = currentTransform.transformedPivot;
        _scaleStartDistance = math.max(8.0, (scenePos - pivot).distance);
        _rotateStartAngle = math.atan2(
          scenePos.dy - pivot.dy,
          scenePos.dx - pivot.dx,
        );
        return;
      }
    }

    _activeTransformHandle = TransformHandleHit.none;
    _selectionController.beginLasso(scenePos);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (widget.eyedropperActive && event.pointer == _eyedropperPointerId) {
      _sampleEyedropperAt(event.localPosition);
      return;
    }

    if (event.pointer == _lassoPointerId) {
      final Offset scenePos = _transformController.toScene(event.localPosition);
      if (_selectionController.isDrawingLasso) {
        _selectionController.appendLassoPoint(scenePos);
        return;
      }

      final StrokeTransform? initial = _transformStartValue;
      final Offset? startScene = _transformStartScene;
      if (initial == null || startScene == null) {
        return;
      }

      if (_activeTransformHandle == TransformHandleHit.move) {
        final Offset delta = scenePos - startScene;
        _selectionController.updateTransform(
          initial.copyWith(
            translateX: initial.translateX + delta.dx,
            translateY: initial.translateY + delta.dy,
          ),
        );
      } else if (_activeTransformHandle.isScaleCorner) {
        final Offset pivot = initial.transformedPivot;
        final double startDist = _scaleStartDistance ?? 1.0;
        final double curDist = math.max(4.0, (scenePos - pivot).distance);
        final double ratio = curDist / startDist;
        _selectionController.updateTransform(
          initial.copyWith(scale: initial.scale * ratio),
        );
      } else if (_activeTransformHandle == TransformHandleHit.rotate) {
        final Offset pivot = initial.transformedPivot;
        final double startAngle = _rotateStartAngle ?? 0.0;
        final double curAngle = math.atan2(
          scenePos.dy - pivot.dy,
          scenePos.dx - pivot.dx,
        );
        final double deltaAngle = ViewportMath.normalizeAngleDelta(
          curAngle - startAngle,
        );
        _selectionController.updateTransform(
          initial.copyWith(rotation: initial.rotation + deltaAngle),
        );
      }
      return;
    }

    if (event.pointer == _activeDrawingPointerId) {
      final ActiveStrokeState? active = _controller.activeStrokeState;
      if (active == null) {
        return;
      }

      // After QuickShape snaps a clean geometric shape, ignore minor stylus
      // tremors until lift-off so the snapped shape stays crisp.
      if (_quickShapeSnapped) {
        return;
      }

      // Reset QuickShape hold timer whenever the stylus moves past slop.
      final Offset? holdAnchor = _quickShapeHoldAnchor;
      if (holdAnchor == null ||
          (event.localPosition - holdAnchor).distance >
              _quickShapeHoldSlopPixels) {
        _scheduleQuickShapeCheck(event.localPosition);
      }

      final Offset rawScenePos = _transformController.toScene(
        event.localPosition,
      );
      final Offset stabilizedScenePos = _stabilizer.filter(rawScenePos);
      final Offset prevScenePos = active.lastPoint.offset;
      if ((stabilizedScenePos - prevScenePos).distanceSquared <
          _minScenePointDistanceSquared) {
        return;
      }

      final StrokePoint nextPoint = _createStrokePoint(
        event,
        scenePosition: stabilizedScenePos,
      );
      _controller.appendPoint(nextPoint);
      widget.onStrokePointAppended?.call(active.id, nextPoint);
      widget.onCursorMoved?.call(nextPoint.offset, true);
      return;
    }

    if (event.kind == PointerDeviceKind.touch &&
        _activeTouchPointers.containsKey(event.pointer)) {
      _activeTouchPointers[event.pointer] = event.localPosition;

      final Offset? initialPos = _tapInitialPositions[event.pointer];
      if (initialPos != null &&
          (event.localPosition - initialPos).distance > _multiTapSlopPixels) {
        _tapDisqualified = true;
      }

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

      final Offset newFocal = Offset(
        (p0.dx + p1.dx) * 0.5,
        (p0.dy + p1.dy) * 0.5,
      );
      final double newSpan = (p1 - p0).distance;
      final double newAngle = math.atan2(p1.dy - p0.dy, p1.dx - p0.dx);

      final Offset? prevFocal = _previousFocalPoint;
      final double? prevSpan = _previousSpan;
      final double? prevAngle = _previousAngle;

      if (prevFocal != null && prevSpan != null && prevAngle != null) {
        final double rawScaleFactor = (prevSpan > 1.0 && newSpan > 1.0)
            ? (newSpan / prevSpan)
            : 1.0;

        double appliedRotation = 0.0;
        if (prevSpan > 20.0 && newSpan > 20.0) {
          final double rawAngleDelta = ViewportMath.normalizeAngleDelta(
            newAngle - prevAngle,
          );
          if (_rotationEngaged) {
            appliedRotation = rawAngleDelta;
          } else {
            _accumulatedRotation += rawAngleDelta;
            if (_accumulatedRotation.abs() >= _rotationActivationRadians) {
              _rotationEngaged = true;
              appliedRotation = rawAngleDelta;
            }
          }
        }

        _transformController.value = ViewportMath.composeTransform(
          currentMatrix: _transformController.value,
          previousFocal: prevFocal,
          currentFocal: newFocal,
          scaleFactor: rawScaleFactor,
          rotationDeltaRadians: appliedRotation,
          minScale: widget.minScale,
          maxScale: widget.maxScale,
        );
      }

      _previousFocalPoint = newFocal;
      _previousSpan = newSpan;
      _previousAngle = newAngle;
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (widget.eyedropperActive && event.pointer == _eyedropperPointerId) {
      final Color picked = _eyedropperSampledColor ?? widget.backgroundColor;
      _clearEyedropperState();
      widget.onColorPicked?.call(picked);
      return;
    }

    if (event.pointer == _lassoPointerId) {
      if (_selectionController.isDrawingLasso) {
        final String activeLayerId =
            widget.layerManager?.activeLayerId ?? DrawingLayer.defaultLayerId;
        _selectionController.finishLasso(
          candidateStrokes: _controller.strokes,
          layerId: activeLayerId,
        );
      }
      _resetLassoPointer();
      _activeTouchPointers.remove(event.pointer);
      return;
    }

    if (event.pointer == _activeDrawingPointerId) {
      _cancelQuickShapeTimer();
      final ActiveStrokeState? active = _controller.activeStrokeState;
      if (active != null && !_quickShapeSnapped) {
        final Offset rawEndPos = _transformController.toScene(
          event.localPosition,
        );
        final Offset endScenePos = _stabilizer.filter(rawEndPos);
        if ((endScenePos - active.lastPoint.offset).distanceSquared >=
            _minScenePointDistanceSquared) {
          final StrokePoint endPoint = _createStrokePoint(
            event,
            scenePosition: endScenePos,
          );
          _controller.appendPoint(endPoint);
          widget.onStrokePointAppended?.call(active.id, endPoint);
        }
        widget.onCursorMoved?.call(endScenePos, false);
      }
      final Stroke? committed = _controller.endStroke();
      _resetDrawingPointer();
      if (committed != null) {
        widget.onStrokeCompleted?.call(committed);

        // Generate real, serializable mirrored strokes when symmetry is active.
        if (widget.symmetryMode != SymmetryMode.off) {
          final RenderBox? box = context.findRenderObject() as RenderBox?;
          final Size canvasSize = box?.size ?? Size.zero;
          if (!canvasSize.isEmpty) {
            final Offset center = Offset(
              canvasSize.width * 0.5,
              canvasSize.height * 0.5,
            );
            final List<Stroke> mirrored =
                SymmetryEngine.generateMirroredStrokes(
                  committed,
                  mode: widget.symmetryMode,
                  center: center,
                  radialAxes: widget.radialAxes,
                );
            for (final Stroke mirrorStroke in mirrored) {
              _controller.addStroke(mirrorStroke);
              widget.onStrokeCompleted?.call(mirrorStroke);
            }
          }
        }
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
    if (event.pointer == _eyedropperPointerId) {
      _clearEyedropperState();
      return;
    }

    if (event.pointer == _lassoPointerId) {
      if (_selectionController.isDrawingLasso) {
        _selectionController.clearSelection();
      }
      _resetLassoPointer();
      _activeTouchPointers.remove(event.pointer);
      return;
    }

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
      _transformController.value = ViewportMath.composeTransform(
        currentMatrix: _transformController.value,
        previousFocal: event.localPosition,
        currentFocal: event.localPosition,
        scaleFactor: scaleFactor,
        rotationDeltaRadians: 0.0,
        minScale: widget.minScale,
        maxScale: widget.maxScale,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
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
            // Capture boundary enables on-demand eyedropper pixel sampling
            // without any saveLayer or BackdropFilter overhead.
            RepaintBoundary(
              key: _captureBoundaryKey,
              child: ColoredBox(
                color: widget.backgroundColor,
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
                          selectionController: _selectionController,
                          referenceImageCache: widget.referenceImageCache,
                          fillImageCache: _fillCache,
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
                          symmetryMode: widget.symmetryMode,
                          radialAxes: widget.radialAxes,
                          renderer: _strokeRenderer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Subtle translucent symmetry axis guides (single Path, zero saveLayer)
            if (widget.symmetryMode != SymmetryMode.off)
              IgnorePointer(
                child: CustomPaint(
                  painter: SymmetryGuidePainter(
                    symmetryMode: widget.symmetryMode,
                    radialAxes: widget.radialAxes,
                    transformationController: _transformController,
                  ),
                ),
              ),

            // Freehand lasso contour, live transformed selection preview,
            // bounding box, corner scale handles, and top rotation handle
            RepaintBoundary(
              child: IgnorePointer(
                child: CustomPaint(
                  isComplex: false,
                  willChange: true,
                  painter: LassoOverlayPainter(
                    selectionController: _selectionController,
                    transformationController: _transformController,
                    layerManager: widget.layerManager,
                    marchingAntsAnimation: _marchingAntsController,
                    renderer: _strokeRenderer,
                  ),
                ),
              ),
            ),

            // Live eyedropper color-loupe preview while sampling
            if (_eyedropperLoupePosition != null &&
                _eyedropperSampledColor != null)
              Positioned(
                key: const Key('eyedropper_loupe'),
                left: _eyedropperLoupePosition!.dx - 28,
                top: (_eyedropperLoupePosition!.dy - 72).clamp(
                  8.0,
                  double.infinity,
                ),
                child: IgnorePointer(
                  child: _EyedropperLoupe(color: _eyedropperSampledColor!),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EyedropperLoupe extends StatelessWidget {
  const _EyedropperLoupe({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final String hex = (color.toARGB32() & 0x00FFFFFF)
        .toRadixString(16)
        .toUpperCase()
        .padLeft(6, '0');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFFFFFFF), width: 3),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x55000000), blurRadius: 8),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xDD181A20),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '#$hex',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF1F5F9),
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ],
    );
  }
}
