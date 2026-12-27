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
import '../models/fill_operation.dart';
import '../models/layer_blend_mode.dart';
import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../models/symmetry_mode.dart';
import '../state/layer_manager.dart';
import 'committed_picture_cache.dart';
import 'drawing_controller.dart';
import 'fill_image_cache.dart';
import 'pressure_normalizer.dart';
import 'reference_image_cache.dart';
import 'symmetry_engine.dart';
import 'template_renderer.dart';

/// Renders [Stroke]s by batching all points of each stroke into a single
/// continuous C1 quadratic Bézier [Path] (zero per-segment draw-call loops,
/// zero per-stroke `saveLayer`, and zero real-time blur filters).
class StrokeRenderer {
  /// Creates a [StrokeRenderer].
  const StrokeRenderer({
    this.pressureNormalizer = const PressureNormalizer(),
  });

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
      clipToAlpha: stroke.clipToAlpha,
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
    bool clipToAlpha = false,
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
        clipToAlpha: clipToAlpha,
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
          clipToAlpha: clipToAlpha,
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
          clipToAlpha: clipToAlpha,
          eraserFallbackColor: null,
        );
        canvas.drawPath(unifiedPath, paint);

      case BrushType.pencil:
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
          clipToAlpha: clipToAlpha,
          eraserFallbackColor: null,
        );
        final Paint corePaint = _createStrokePaint(
          color: color,
          width: math.max(0.8, metrics.width * 0.84),
          alpha: effectiveAlpha * 0.78,
          isEraser: false,
          clipToAlpha: clipToAlpha,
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
          clipToAlpha: false,
          eraserFallbackColor: eraserFallbackColor,
        );
        canvas.drawPath(unifiedPath, paint);
    }
  }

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
    required bool clipToAlpha,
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
      clipToAlpha: clipToAlpha,
      eraserFallbackColor: eraserFallbackColor,
    )..style = PaintingStyle.fill;

    canvas.drawCircle(point.offset, width * 0.5, paint);
  }

  Paint _createStrokePaint({
    required Color color,
    required double width,
    required double alpha,
    required bool isEraser,
    required bool clipToAlpha,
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
        ..blendMode = clipToAlpha ? BlendMode.srcATop : BlendMode.srcOver;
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

/// Paints all committed strokes, flood fills, and template layers in exact
/// `DrawingLayer.order`, applying `LayerBlendMode` and `alphaLock` clipping
/// with minimal `saveLayer` usage (zero `saveLayer` on normal layers without
/// erasers or alpha-locked strokes).
class CommittedStrokesPainter extends CustomPainter {
  /// Creates a [CommittedStrokesPainter].
  CommittedStrokesPainter({
    required this.controller,
    this.transformationController,
    this.layerManager,
    this.referenceImageCache,
    this.fillImageCache,
    this.pictureCache,
    this.renderer = const StrokeRenderer(),
    this.templateRenderer = const TemplateRenderer(),
  }) : super(
         repaint: Listenable.merge(<Listenable?>[
           controller.committedListenable,
           transformationController,
           layerManager,
           referenceImageCache,
           fillImageCache,
         ]),
       );

  final DrawingController controller;
  final TransformationController? transformationController;
  final LayerManager? layerManager;
  final ReferenceImageCache? referenceImageCache;
  final FillImageCache? fillImageCache;
  final CommittedPictureCache? pictureCache;
  final StrokeRenderer renderer;
  final TemplateRenderer templateRenderer;

  @override
  void paint(Canvas canvas, Size size) {
    final LayerManager? manager = layerManager;
    final List<Stroke> allStrokes = controller.strokes;
    final List<FillOperation> allFills = controller.fills;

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

    final Map<String, List<FillOperation>> fillsByLayer =
        <String, List<FillOperation>>{};
    for (final FillOperation fill in allFills) {
      fillsByLayer
          .putIfAbsent(fill.layerId, () => <FillOperation>[])
          .add(fill);
    }

    pictureCache?.pruneUnused(
      layers.map<String>((DrawingLayer l) => l.id).toSet(),
    );
    fillImageCache?.pruneUnused(
      controller.history.fillTimeline.map<String>((FillOperation f) => f.id).toSet(),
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

        final bool needsBlendLayer = layer.blendMode != LayerBlendMode.normal;
        if (needsBlendLayer) {
          canvas.saveLayer(
            viewportRect,
            Paint()
              ..blendMode = layer.blendMode.flutterBlendMode
              ..color = Color.fromRGBO(0, 0, 0, layer.opacity),
          );
        }

        canvas.save();
        canvas.transform(matrix.storage);
        templateRenderer.paintTemplate(
          canvas: canvas,
          visibleSceneRect: visibleSceneRect,
          viewportSize: size,
          template: template,
          viewportScale: viewportScale,
          opacity: needsBlendLayer ? 1.0 : layer.opacity,
          referenceImage: refImage,
        );
        canvas.restore();

        if (needsBlendLayer) {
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
      final bool hasAlphaLockedStroke = layerStrokes.any(
        (Stroke s) => s.clipToAlpha,
      );
      final bool hasCustomBlend = layer.blendMode != LayerBlendMode.normal;
      final bool needsSaveLayer =
          hasEraser || hasAlphaLockedStroke || hasCustomBlend;

      if (needsSaveLayer) {
        canvas.saveLayer(
          viewportRect,
          Paint()
            ..blendMode = layer.blendMode.flutterBlendMode
            ..color = Color.fromRGBO(0, 0, 0, layer.opacity),
        );
      }

      final double bakedOpacity = needsSaveLayer ? 1.0 : layer.opacity;
      canvas.save();
      canvas.transform(matrix.storage);
      final CommittedPictureCache? cache = pictureCache;
      if (cache != null) {
        canvas.drawPicture(
          cache.getOrRecord(
            layerId: layer.id,
            strokes: layerStrokes,
            fills: layerFills,
            fillImageCache: fillImageCache,
            layerOpacity: bakedOpacity,
            renderer: renderer,
          ),
        );
      } else {
        for (final Stroke stroke in layerStrokes) {
          renderer.paintStroke(canvas, stroke, layerOpacity: bakedOpacity);
        }
      }
      canvas.restore();

      if (needsSaveLayer) {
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
        oldDelegate.fillImageCache != fillImageCache ||
        oldDelegate.pictureCache != pictureCache ||
        oldDelegate.renderer != renderer ||
        oldDelegate.templateRenderer != templateRenderer;
  }
}

/// Paints only the currently active stroke(s) — plus live mirrored symmetry
/// previews — with zero `saveLayer` allocations for smooth 120Hz+ feedback.
class ActiveStrokePainter extends CustomPainter {
  /// Creates an [ActiveStrokePainter].
  ActiveStrokePainter({
    required this.controller,
    required this.backgroundColor,
    this.transformationController,
    this.layerManager,
    this.symmetryMode = SymmetryMode.off,
    this.radialAxes = 6,
    this.renderer = const StrokeRenderer(),
  }) : super(
         repaint: Listenable.merge(<Listenable?>[
           controller.activeStrokeListenable,
           transformationController,
           layerManager,
         ]),
       );

  final DrawingController controller;
  final Color backgroundColor;
  final TransformationController? transformationController;
  final LayerManager? layerManager;
  final SymmetryMode symmetryMode;
  final int radialAxes;
  final StrokeRenderer renderer;

  @override
  void paint(Canvas canvas, Size size) {
    final List<ActiveStrokeState> remotes = controller.remoteActiveStrokes;
    final ActiveStrokeState? local = controller.activeStrokeState;
    if (remotes.isEmpty && local == null) {
      return;
    }

    for (final ActiveStrokeState remote in remotes) {
      _paintActiveState(canvas, size, remote, mirrorForSymmetry: false);
    }
    if (local != null) {
      _paintActiveState(
        canvas,
        size,
        local,
        mirrorForSymmetry: symmetryMode != SymmetryMode.off,
      );
    }
  }

  void _paintActiveState(
    Canvas canvas,
    Size size,
    ActiveStrokeState active, {
    required bool mirrorForSymmetry,
  }) {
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

    final double effectiveOpacity = active.isEraser
        ? 1.0
        : (active.opacity * layerOpacity);

    renderer.paintStrokePoints(
      canvas,
      points: active.points,
      color: active.color,
      baseWidth: active.baseWidth,
      brushType: active.brushType,
      isEraser: active.isEraser,
      opacity: effectiveOpacity,
      eraserFallbackColor: eraserPreviewColor,
    );

    if (mirrorForSymmetry && symmetryMode != SymmetryMode.off) {
      final Offset center = Offset(size.width * 0.5, size.height * 0.5);
      final List<List<StrokePoint>> mirroredBranches =
          SymmetryEngine.mirrorStrokePoints(
            active.points,
            mode: symmetryMode,
            center: center,
            radialAxes: radialAxes,
            includePrimary: false,
          );
      for (final List<StrokePoint> branch in mirroredBranches) {
        renderer.paintStrokePoints(
          canvas,
          points: branch,
          color: active.color,
          baseWidth: active.baseWidth,
          brushType: active.brushType,
          isEraser: active.isEraser,
          opacity: effectiveOpacity,
          eraserFallbackColor: eraserPreviewColor,
        );
      }
    }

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
        oldDelegate.symmetryMode != symmetryMode ||
        oldDelegate.radialAxes != radialAxes ||
        oldDelegate.renderer != renderer;
  }
}

/// Renders a subtle translucent symmetry axis guide overlay using a single
/// batched [Path] (zero `saveLayer`, zero blur).
class SymmetryGuidePainter extends CustomPainter {
  /// Creates a [SymmetryGuidePainter].
  SymmetryGuidePainter({
    required this.symmetryMode,
    required this.radialAxes,
    this.transformationController,
  }) : super(repaint: transformationController);

  final SymmetryMode symmetryMode;
  final int radialAxes;
  final TransformationController? transformationController;

  @override
  void paint(Canvas canvas, Size size) {
    if (symmetryMode == SymmetryMode.off || size.isEmpty) {
      return;
    }

    final Matrix4 matrix =
        transformationController?.value ?? Matrix4.identity();
    final double scale = matrix.getMaxScaleOnAxis().clamp(0.25, 10.0);
    final Rect viewportRect = Offset.zero & size;
    final Matrix4? inverse = Matrix4.tryInvert(matrix);
    final Rect sceneRect = inverse != null
        ? MatrixUtils.transformRect(inverse, viewportRect)
        : viewportRect;

    final Offset center = Offset(size.width * 0.5, size.height * 0.5);
    final double maxR =
        math.sqrt(
          math.pow(
                math.max(
                  (sceneRect.left - center.dx).abs(),
                  (sceneRect.right - center.dx).abs(),
                ),
                2,
              ) +
              math.pow(
                math.max(
                  (sceneRect.top - center.dy).abs(),
                  (sceneRect.bottom - center.dy).abs(),
                ),
                2,
              ),
        ) +
        48.0;

    final Path guidePath = Path();

    switch (symmetryMode) {
      case SymmetryMode.off:
        return;
      case SymmetryMode.vertical:
        guidePath
          ..moveTo(center.dx, sceneRect.top - 48)
          ..lineTo(center.dx, sceneRect.bottom + 48);
      case SymmetryMode.horizontal:
        guidePath
          ..moveTo(sceneRect.left - 48, center.dy)
          ..lineTo(sceneRect.right + 48, center.dy);
      case SymmetryMode.quadrant:
        guidePath
          ..moveTo(center.dx, sceneRect.top - 48)
          ..lineTo(center.dx, sceneRect.bottom + 48)
          ..moveTo(sceneRect.left - 48, center.dy)
          ..lineTo(sceneRect.right + 48, center.dy);
      case SymmetryMode.radial:
        final int count = radialAxes.clamp(2, 12);
        for (int i = 0; i < count; i++) {
          final double angle = (i * 2.0 * math.pi) / count;
          guidePath
            ..moveTo(center.dx, center.dy)
            ..lineTo(
              center.dx + (math.cos(angle) * maxR),
              center.dy + (math.sin(angle) * maxR),
            );
        }
    }

    canvas.save();
    canvas.transform(matrix.storage);
    canvas.drawPath(
      guidePath,
      Paint()
        ..color = const Color(0x6660A5FA)
        ..strokeWidth = 1.4 / scale
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(
      center,
      4.0 / scale,
      Paint()
        ..color = const Color(0xAA60A5FA)
        ..style = PaintingStyle.fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SymmetryGuidePainter oldDelegate) {
    return oldDelegate.symmetryMode != symmetryMode ||
        oldDelegate.radialAxes != radialAxes ||
        oldDelegate.transformationController != transformationController;
  }
}
