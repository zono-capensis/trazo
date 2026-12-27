import 'dart:math' as math;
import 'dart:ui'
    show
        BlendMode,
        Canvas,
        Color,
        Image,
        Offset,
        Paint,
        PaintingStyle,
        Path,
        Rect,
        Size,
        StrokeCap,
        StrokeJoin;

import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter/rendering.dart' show CustomPainter;
import 'package:flutter/widgets.dart'
    show Matrix4, MatrixUtils, TransformationController;

import '../models/brush_type.dart';
import '../models/canvas_template.dart';
import '../models/drawing_layer.dart';
import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../state/layer_manager.dart';
import 'committed_picture_cache.dart';
import 'drawing_controller.dart';
import 'pressure_normalizer.dart';
import 'reference_image_cache.dart';
import 'template_renderer.dart';

/// Renders [Stroke]s by batching all points of each stroke into a single
/// continuous C1 quadratic Bézier [Path] (zero per-segment draw-call loops,
/// zero per-stroke `saveLayer`, and zero real-time blur filters) for smooth,
/// memory-safe performance on high-refresh-rate Android tablets.
class StrokeRenderer {
  /// Creates a [StrokeRenderer].
  const StrokeRenderer({
    this.pressureNormalizer = const PressureNormalizer(),
  });

  /// Effective opacity scaling applied to marker strokes so highlighters
  /// remain semi-transparent even at 100% user opacity.
  static const double _markerOpacityScale = 0.65;

  /// Pressure normalizer used to resolve stroke widths from stylus telemetry.
  final PressureNormalizer pressureNormalizer;

  /// Paints an immutable [Stroke] onto [canvas], baking [layerOpacity] directly
  /// into paint alpha to avoid offscreen `saveLayer` allocations.
  void paintStroke(
    Canvas canvas,
    Stroke stroke, {
    double layerOpacity = 1.0,
    Color? eraserFallbackColor,
  }) {
    paintStrokePoints(
      canvas,
      points: stroke.points,
      color: stroke.color,
      baseWidth: stroke.baseWidth,
      brushType: stroke.brushType,
      isEraser: stroke.isEraser,
      opacity: stroke.opacity * layerOpacity,
      eraserFallbackColor: eraserFallbackColor,
    );
  }

  /// Paints raw stroke point data onto [canvas] as a single smooth quadratic
  /// Bézier [Path].
  void paintStrokePoints(
    Canvas canvas, {
    required List<StrokePoint> points,
    required Color color,
    required double baseWidth,
    BrushType brushType = BrushType.pen,
    required bool isEraser,
    double opacity = 1.0,
    Color? eraserFallbackColor,
  }) {
    final int count = points.length;
    if (count == 0) {
      return;
    }

    final BrushType effectiveBrush = isEraser ? BrushType.eraser : brushType;
    final double clampedOpacity = opacity.clamp(0.0, 1.0);
    if (effectiveBrush != BrushType.eraser && clampedOpacity <= 0.0) {
      return;
    }

    final _StrokeMetrics metrics = _computeMetrics(
      points: points,
      baseWidth: baseWidth,
      brushType: effectiveBrush,
      isEraser: effectiveBrush == BrushType.eraser,
    );

    if (count == 1) {
      _paintSingleDot(
        canvas: canvas,
        point: points[0],
        width: metrics.width,
        color: color,
        brushType: effectiveBrush,
        opacity: clampedOpacity,
        eraserFallbackColor: eraserFallbackColor,
      );
      return;
    }

    final Path unifiedPath = _buildQuadraticBezierPath(points);

    switch (effectiveBrush) {
      case BrushType.pen:
        final Paint paint = _createStrokePaint(
          color: color,
          width: metrics.width,
          alpha: clampedOpacity,
          isEraser: false,
          eraserFallbackColor: null,
        );
        canvas.drawPath(unifiedPath, paint);

      case BrushType.marker:
        final double markerAlpha = (clampedOpacity * _markerOpacityScale).clamp(
          0.05,
          0.80,
        );
        final Paint paint = _createStrokePaint(
          color: color,
          width: metrics.width,
          alpha: markerAlpha,
          isEraser: false,
          eraserFallbackColor: null,
        );
        // Single unified Path guarantees uniform alpha with zero dark joints
        // and zero `saveLayer` overhead.
        canvas.drawPath(unifiedPath, paint);

      case BrushType.pencil:
        // Soft graphite dual-pass using the exact same single Path (no blur
        // filter and no per-point drawCircle loops).
        final double graphiteDensity = _pencilAlphaForPressure(
          metrics.averagePressure,
        );
        final double effectiveAlpha = (graphiteDensity * clampedOpacity).clamp(
          0.04,
          0.92,
        );

        final Paint haloPaint = _createStrokePaint(
          color: color,
          width: metrics.width * 1.28,
          alpha: effectiveAlpha * 0.26,
          isEraser: false,
          eraserFallbackColor: null,
        );
        final Paint corePaint = _createStrokePaint(
          color: color,
          width: math.max(0.8, metrics.width * 0.84),
          alpha: effectiveAlpha * 0.78,
          isEraser: false,
          eraserFallbackColor: null,
        );
        canvas.drawPath(unifiedPath, haloPaint);
        canvas.drawPath(unifiedPath, corePaint);

      case BrushType.eraser:
        final Paint paint = _createStrokePaint(
          color: color,
          width: metrics.width,
          alpha: 1.0,
          isEraser: true,
          eraserFallbackColor: eraserFallbackColor,
        );
        canvas.drawPath(unifiedPath, paint);
    }
  }

  /// Builds a single C1-continuous midpoint quadratic Bézier [Path] covering
  /// all [points].
  Path _buildQuadraticBezierPath(List<StrokePoint> points) {
    final Path path = Path();
    final int count = points.length;

    path.moveTo(points[0].x, points[0].y);
    if (count == 2) {
      path.lineTo(points[1].x, points[1].y);
      return path;
    }

    final Offset firstMid = _midpoint(points[0].offset, points[1].offset);
    path.lineTo(firstMid.dx, firstMid.dy);

    for (int i = 1; i < count - 1; i++) {
      final StrokePoint control = points[i];
      final StrokePoint next = points[i + 1];
      final Offset mid = _midpoint(control.offset, next.offset);
      path.quadraticBezierTo(control.x, control.y, mid.dx, mid.dy);
    }

    final StrokePoint last = points[count - 1];
    path.lineTo(last.x, last.y);
    return path;
  }

  void _paintSingleDot({
    required Canvas canvas,
    required StrokePoint point,
    required double width,
    required Color color,
    required BrushType brushType,
    required double opacity,
    required Color? eraserFallbackColor,
  }) {
    final bool isEraser = brushType == BrushType.eraser;
    double alpha = opacity;
    if (brushType == BrushType.marker) {
      alpha = (opacity * _markerOpacityScale).clamp(0.05, 0.80);
    } else if (brushType == BrushType.pencil) {
      alpha = (_pencilAlphaForPressure(point.pressure) * opacity).clamp(
        0.04,
        0.92,
      );
    }

    final Paint paint = _createStrokePaint(
      color: color,
      width: width,
      alpha: alpha,
      isEraser: isEraser,
      eraserFallbackColor: eraserFallbackColor,
    )..style = PaintingStyle.fill;

    canvas.drawCircle(point.offset, width * 0.5, paint);
  }

  Paint _createStrokePaint({
    required Color color,
    required double width,
    required double alpha,
    required bool isEraser,
    required Color? eraserFallbackColor,
  }) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    if (isEraser) {
      if (eraserFallbackColor != null) {
        paint
          ..color = eraserFallbackColor
          ..blendMode = BlendMode.srcOver;
      } else {
        paint
          ..color = const Color(0x00000000)
          ..blendMode = BlendMode.clear;
      }
    } else {
      final Color opaqueInk = Color(color.toARGB32() | 0xFF000000);
      paint
        ..color = opaqueInk.withValues(alpha: alpha.clamp(0.0, 1.0))
        ..blendMode = BlendMode.srcOver;
    }

    return paint;
  }

  _StrokeMetrics _computeMetrics({
    required List<StrokePoint> points,
    required double baseWidth,
    required BrushType brushType,
    required bool isEraser,
  }) {
    double sumPressure = 0.0;
    double sumTilt = 0.0;
    for (final StrokePoint point in points) {
      sumPressure += point.pressure.isFinite
          ? point.pressure.clamp(0.0, 1.0)
          : pressureNormalizer.defaultPressure;
      sumTilt += point.tilt.isFinite ? point.tilt : 0.0;
    }
    final double avgPressure = sumPressure / points.length;
    final double avgTilt = sumTilt / points.length;
    final double resolvedWidth = pressureNormalizer.resolveStrokeWidth(
      baseWidth: baseWidth,
      pressure: avgPressure,
      brushType: brushType,
      tilt: avgTilt,
      isEraser: isEraser,
    );
    return _StrokeMetrics(width: resolvedWidth, averagePressure: avgPressure);
  }

  double _pencilAlphaForPressure(double pressure) {
    final double clamped = pressure.isFinite ? pressure.clamp(0.0, 1.0) : 0.5;
    return (0.22 + (0.68 * clamped)).clamp(0.18, 0.90);
  }

  static Offset _midpoint(Offset a, Offset b) {
    return Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
  }
}

class _StrokeMetrics {
  const _StrokeMetrics({required this.width, required this.averagePressure});

  final double width;
  final double averagePressure;
}

/// Paints all committed strokes and template layers in their exact z-order
/// (`DrawingLayer.order`) using per-layer [ui.Picture] caching and minimizing
/// offscreen `saveLayer` allocations (only used when a layer actually contains
/// eraser strokes requiring `BlendMode.clear` isolation).
class CommittedStrokesPainter extends CustomPainter {
  /// Creates a [CommittedStrokesPainter].
  CommittedStrokesPainter({
    required this.controller,
    this.transformationController,
    this.layerManager,
    this.referenceImageCache,
    this.pictureCache,
    this.renderer = const StrokeRenderer(),
    this.templateRenderer = const TemplateRenderer(),
  }) : super(
         repaint: Listenable.merge(<Listenable?>[
           controller.committedListenable,
           transformationController,
           layerManager,
           referenceImageCache,
         ]),
       );

  /// Controller providing the list of committed strokes.
  final DrawingController controller;

  /// Optional viewport transform applied before painting scene-space content.
  final TransformationController? transformationController;

  /// Optional layer manager governing layer order, visibility, opacity, and
  /// template layers. When `null`, all strokes render in a single flat layer.
  final LayerManager? layerManager;

  /// Optional decoded image cache for reference image template layers.
  final ReferenceImageCache? referenceImageCache;

  /// Optional per-layer `ui.Picture` cache avoiding Path rebuilds on zoom/pan.
  final CommittedPictureCache? pictureCache;

  /// Renderer used to draw each stroke.
  final StrokeRenderer renderer;

  /// Renderer used to draw vector templates and reference images.
  final TemplateRenderer templateRenderer;

  @override
  void paint(Canvas canvas, Size size) {
    final LayerManager? manager = layerManager;
    final List<Stroke> allStrokes = controller.strokes;

    if (manager == null) {
      _paintFlatStrokes(canvas, size, allStrokes);
      return;
    }

    final List<DrawingLayer> layers = manager.layers;
    if (layers.isEmpty) {
      return;
    }

    final Map<String, List<Stroke>> strokesByLayer = <String, List<Stroke>>{};
    for (final Stroke stroke in allStrokes) {
      strokesByLayer
          .putIfAbsent(stroke.layerId, () => <Stroke>[])
          .add(stroke);
    }

    pictureCache?.pruneUnused(
      layers.map<String>((DrawingLayer l) => l.id).toSet(),
    );

    final Matrix4 matrix =
        transformationController?.value ?? Matrix4.identity();
    final double viewportScale = matrix.getMaxScaleOnAxis();
    final Rect viewportRect = Offset.zero & size;
    final Matrix4? inverse = Matrix4.tryInvert(matrix);
    final Rect visibleSceneRect = inverse != null
        ? MatrixUtils.transformRect(inverse, viewportRect)
        : viewportRect;

    for (final DrawingLayer layer in layers) {
      if (!layer.isVisible || layer.opacity <= 0.0) {
        continue;
      }

      if (layer.isTemplateLayer) {
        final CanvasTemplate? template = layer.template;
        if (template == null || template.type == CanvasTemplateType.blank) {
          continue;
        }
        final Image? refImage =
            (template.isReferenceImage && template.imagePath != null)
            ? referenceImageCache?.getImage(template.imagePath!)
            : null;
        if (template.isReferenceImage && refImage == null) {
          continue;
        }

        // Layer opacity is baked directly into TemplateRenderer paints (zero saveLayer).
        canvas.save();
        canvas.transform(matrix.storage);
        templateRenderer.paintTemplate(
          canvas: canvas,
          visibleSceneRect: visibleSceneRect,
          viewportSize: size,
          template: template,
          viewportScale: viewportScale,
          opacity: layer.opacity,
          referenceImage: refImage,
        );
        canvas.restore();
        continue;
      }

      final List<Stroke>? layerStrokes = strokesByLayer[layer.id];
      if (layerStrokes == null || layerStrokes.isEmpty) {
        continue;
      }

      final bool hasEraser = layerStrokes.any((Stroke s) => s.isEraser);
      // Only allocate an offscreen layer when BlendMode.clear isolation is required.
      if (hasEraser) {
        canvas.saveLayer(
          viewportRect,
          Paint()..color = Color.fromRGBO(0, 0, 0, layer.opacity),
        );
      }

      final double strokeLayerOpacity = hasEraser ? 1.0 : layer.opacity;
      canvas.save();
      canvas.transform(matrix.storage);
      final CommittedPictureCache? cache = pictureCache;
      if (cache != null) {
        canvas.drawPicture(
          cache.getOrRecord(
            layerId: layer.id,
            strokes: layerStrokes,
            layerOpacity: strokeLayerOpacity,
            renderer: renderer,
          ),
        );
      } else {
        for (final Stroke stroke in layerStrokes) {
          renderer.paintStroke(
            canvas,
            stroke,
            layerOpacity: strokeLayerOpacity,
          );
        }
      }
      canvas.restore();

      if (hasEraser) {
        canvas.restore();
      }
    }
  }

  void _paintFlatStrokes(Canvas canvas, Size size, List<Stroke> strokes) {
    if (strokes.isEmpty) {
      return;
    }

    final bool hasEraser = strokes.any((Stroke stroke) => stroke.isEraser);
    if (hasEraser) {
      canvas.saveLayer(Offset.zero & size, Paint());
    }

    canvas.save();
    final TransformationController? transform = transformationController;
    if (transform != null) {
      canvas.transform(transform.value.storage);
    }

    for (final Stroke stroke in strokes) {
      renderer.paintStroke(canvas, stroke);
    }

    canvas.restore();

    if (hasEraser) {
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CommittedStrokesPainter oldDelegate) {
    return oldDelegate.controller != controller ||
        oldDelegate.transformationController != transformationController ||
        oldDelegate.layerManager != layerManager ||
        oldDelegate.referenceImageCache != referenceImageCache ||
        oldDelegate.pictureCache != pictureCache ||
        oldDelegate.renderer != renderer ||
        oldDelegate.templateRenderer != templateRenderer;
  }
}

/// Paints only the currently active stroke(s) from [controller] with zero
/// `saveLayer` allocations for smooth 120Hz+ S Pen / Lenovo Pen feedback.
class ActiveStrokePainter extends CustomPainter {
  /// Creates an [ActiveStrokePainter].
  ActiveStrokePainter({
    required this.controller,
    required this.backgroundColor,
    this.transformationController,
    this.layerManager,
    this.renderer = const StrokeRenderer(),
  }) : super(
         repaint: Listenable.merge(<Listenable?>[
           controller.activeStrokeListenable,
           transformationController,
           layerManager,
         ]),
       );

  /// Controller providing local & remote active stroke states.
  final DrawingController controller;

  /// Canvas background color used to preview live erasing over committed ink.
  final Color backgroundColor;

  /// Optional viewport transform applied before painting scene-space strokes.
  final TransformationController? transformationController;

  /// Optional layer manager used to apply active layer opacity while drawing.
  final LayerManager? layerManager;

  /// Renderer used to draw the active stroke.
  final StrokeRenderer renderer;

  @override
  void paint(Canvas canvas, Size size) {
    final List<ActiveStrokeState> remotes = controller.remoteActiveStrokes;
    final ActiveStrokeState? local = controller.activeStrokeState;
    if (remotes.isEmpty && local == null) {
      return;
    }

    for (final ActiveStrokeState remote in remotes) {
      _paintActiveState(canvas, remote);
    }
    if (local != null) {
      _paintActiveState(canvas, local);
    }
  }

  void _paintActiveState(Canvas canvas, ActiveStrokeState active) {
    final DrawingLayer? targetLayer = layerManager?.getById(active.layerId);
    if (targetLayer != null &&
        (!targetLayer.isVisible || targetLayer.opacity <= 0.0)) {
      return;
    }

    final double layerOpacity = targetLayer?.opacity ?? 1.0;
    final bool hasVisibleLayersBelow = _hasVisibleLayersBelow(active.layerId);
    final Color? eraserPreviewColor = active.isEraser
        ? (hasVisibleLayersBelow
              ? backgroundColor.withValues(alpha: 0.65)
              : backgroundColor)
        : null;

    canvas.save();
    final TransformationController? transform = transformationController;
    if (transform != null) {
      canvas.transform(transform.value.storage);
    }

    renderer.paintStrokePoints(
      canvas,
      points: active.points,
      color: active.color,
      baseWidth: active.baseWidth,
      brushType: active.brushType,
      isEraser: active.isEraser,
      opacity: active.isEraser ? 1.0 : (active.opacity * layerOpacity),
      eraserFallbackColor: eraserPreviewColor,
    );

    canvas.restore();
  }

  bool _hasVisibleLayersBelow(String layerId) {
    final LayerManager? manager = layerManager;
    if (manager == null) {
      return false;
    }
    for (final DrawingLayer layer in manager.layers) {
      if (layer.id == layerId) {
        return false;
      }
      if (layer.isVisible && layer.opacity > 0.0) {
        return true;
      }
    }
    return false;
  }

  @override
  bool shouldRepaint(covariant ActiveStrokePainter oldDelegate) {
    return oldDelegate.controller != controller ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.transformationController != transformationController ||
        oldDelegate.layerManager != layerManager ||
        oldDelegate.renderer != renderer;
  }
}
