import 'dart:math' as math;
import 'dart:ui'
    show
        BlendMode,
        BlurStyle,
        Canvas,
        Color,
        Image,
        MaskFilter,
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

/// Renders [Stroke]s using C1-continuous midpoint quadratic Bézier curves with
/// brush-specific styling (`pen`, `pencil`, `marker`, `eraser`) and
/// pressure-sensitive variable stroke width.
class StrokeRenderer {
  /// Creates a [StrokeRenderer].
  const StrokeRenderer({
    this.pressureNormalizer = const PressureNormalizer(),
  });

  /// Threshold (in logical px) of width change across a Bézier segment above
  /// which the curve is subdivided via De Casteljau for seamless tapering.
  static const double _widthSubdivisionThreshold = 0.35;

  /// Maximum sub-Bézier subdivisions per curve segment to bound frame cost.
  static const int _maxSubdivisions = 6;

  /// Effective opacity cap/scaling applied to marker strokes so highlighters
  /// remain semi-transparent even at 100% user opacity.
  static const double _markerOpacityScale = 0.65;

  /// Pressure normalizer used to compute per-point stroke widths.
  final PressureNormalizer pressureNormalizer;

  /// Paints an immutable [Stroke] onto [canvas].
  void paintStroke(
    Canvas canvas,
    Stroke stroke, {
    Color? eraserFallbackColor,
  }) {
    paintStrokePoints(
      canvas,
      points: stroke.points,
      color: stroke.color,
      baseWidth: stroke.baseWidth,
      brushType: stroke.brushType,
      isEraser: stroke.isEraser,
      opacity: stroke.opacity,
      eraserFallbackColor: eraserFallbackColor,
    );
  }

  /// Paints raw stroke point data onto [canvas].
  ///
  /// When [isEraser] is true (or [brushType] is [BrushType.eraser]):
  /// - If [eraserFallbackColor] is null, paints with [BlendMode.clear]
  ///   (intended for use inside `canvas.saveLayer`).
  /// - If [eraserFallbackColor] is provided, paints with [BlendMode.srcOver]
  ///   using that color so live eraser previews render over committed layers
  ///   without forcing a full-canvas repaint.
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

    switch (effectiveBrush) {
      case BrushType.pen:
        _paintUniformStroke(
          canvas: canvas,
          points: points,
          color: color,
          baseWidth: baseWidth,
          brushType: BrushType.pen,
          isEraser: false,
          layerOpacity: clampedOpacity,
        );
      case BrushType.marker:
        final double markerAlpha = (clampedOpacity * _markerOpacityScale).clamp(
          0.05,
          0.80,
        );
        _paintUniformStroke(
          canvas: canvas,
          points: points,
          color: color,
          baseWidth: baseWidth,
          brushType: BrushType.marker,
          isEraser: false,
          layerOpacity: markerAlpha,
        );
      case BrushType.pencil:
        _paintPencilStroke(
          canvas: canvas,
          points: points,
          color: color,
          baseWidth: baseWidth,
          opacity: clampedOpacity,
        );
      case BrushType.eraser:
        _paintUniformStroke(
          canvas: canvas,
          points: points,
          color: color,
          baseWidth: baseWidth,
          brushType: BrushType.eraser,
          isEraser: true,
          layerOpacity: 1.0,
          eraserFallbackColor: eraserFallbackColor,
        );
    }
  }

  /// Paints `pen`, `marker`, and `eraser` strokes.
  ///
  /// When [layerOpacity] < 1.0, wraps the stroke in `canvas.saveLayer` and
  /// draws internal Bézier segments at full opacity so overlapping round joins
  /// never create dark "beading" artifacts.
  void _paintUniformStroke({
    required Canvas canvas,
    required List<StrokePoint> points,
    required Color color,
    required double baseWidth,
    required BrushType brushType,
    required bool isEraser,
    required double layerOpacity,
    Color? eraserFallbackColor,
  }) {
    final bool useOpacityLayer = !isEraser && layerOpacity < 0.999;
    if (useOpacityLayer) {
      canvas.saveLayer(
        null,
        Paint()..color = Color.fromRGBO(0, 0, 0, layerOpacity),
      );
    }

    final Color opaqueInk = Color(color.toARGB32() | 0xFF000000);
    final Paint paint = _createBasePaint(
      color: opaqueInk,
      isEraser: isEraser,
      eraserFallbackColor: eraserFallbackColor,
    );

    _paintBezierChain(
      canvas: canvas,
      points: points,
      baseWidth: baseWidth,
      brushType: brushType,
      isEraser: isEraser,
      paint: paint,
    );

    if (useOpacityLayer) {
      canvas.restore();
    }
  }

  /// Paints a soft graphite pencil stroke whose density and subtle paper-tooth
  /// grain react deterministically to stylus pressure.
  void _paintPencilStroke({
    required Canvas canvas,
    required List<StrokePoint> points,
    required Color color,
    required double baseWidth,
    required double opacity,
  }) {
    final bool useOpacityLayer = opacity < 0.999;
    if (useOpacityLayer) {
      canvas.saveLayer(
        null,
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }

    final Color baseInk = Color(color.toARGB32() | 0xFF000000);
    final int count = points.length;

    // Pass 1: Soft graphite halo (gives subtle paper-tooth softness).
    final Paint softPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.75);

    // Pass 2: Crisp graphite core + deterministic micro-grain stippling.
    final Paint corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final Paint grainPaint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    if (count == 1) {
      final StrokePoint p = points[0];
      final double width = _widthForPoint(
        point: p,
        baseWidth: baseWidth,
        brushType: BrushType.pencil,
        isEraser: false,
      );
      final double alpha = _pencilAlphaForPressure(p.pressure);
      softPaint
        ..style = PaintingStyle.fill
        ..color = baseInk.withValues(alpha: alpha * 0.35);
      canvas.drawCircle(p.offset, width * 0.6, softPaint);

      grainPaint.color = baseInk.withValues(alpha: alpha * 0.75);
      canvas.drawCircle(p.offset, width * 0.42, grainPaint);
      _paintPencilGrainCluster(
        canvas: canvas,
        center: p.offset,
        radius: width * 0.55,
        seed: 1,
        color: baseInk.withValues(alpha: alpha * 0.5),
        paint: grainPaint,
      );
      if (useOpacityLayer) {
        canvas.restore();
      }
      return;
    }

    final Path path = Path();

    void drawPencilSegment({
      required Offset start,
      required Offset? control,
      required Offset end,
      required double width,
      required double pressure,
      required int segmentIndex,
    }) {
      final double alpha = _pencilAlphaForPressure(pressure);

      // Soft translucent graphite bed.
      softPaint
        ..color = baseInk.withValues(alpha: alpha * 0.30)
        ..strokeWidth = width * 1.22;

      // Textured graphite core.
      corePaint
        ..color = baseInk.withValues(alpha: alpha * 0.68)
        ..strokeWidth = math.max(0.8, width * 0.82);

      path.reset();
      path.moveTo(start.dx, start.dy);
      if (control != null) {
        path.quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
      } else {
        path.lineTo(end.dx, end.dy);
      }
      canvas.drawPath(path, softPaint);
      canvas.drawPath(path, corePaint);

      // Deterministic graphite grain particles along the segment.
      final Offset mid = control != null
          ? Offset(
              (start.dx + (2.0 * control.dx) + end.dx) * 0.25,
              (start.dy + (2.0 * control.dy) + end.dy) * 0.25,
            )
          : _midpoint(start, end);

      _paintPencilGrainCluster(
        canvas: canvas,
        center: mid,
        radius: width * 0.52,
        seed: segmentIndex,
        color: baseInk.withValues(alpha: alpha * 0.52),
        paint: grainPaint,
      );
    }

    if (count == 2) {
      final StrokePoint p0 = points[0];
      final StrokePoint p1 = points[1];
      final double w =
          (_widthForPoint(
                point: p0,
                baseWidth: baseWidth,
                brushType: BrushType.pencil,
                isEraser: false,
              ) +
              _widthForPoint(
                point: p1,
                baseWidth: baseWidth,
                brushType: BrushType.pencil,
                isEraser: false,
              )) *
          0.5;
      drawPencilSegment(
        start: p0.offset,
        control: null,
        end: p1.offset,
        width: w,
        pressure: (p0.pressure + p1.pressure) * 0.5,
        segmentIndex: 1,
      );
    } else {
      final StrokePoint first = points[0];
      final StrokePoint second = points[1];
      final Offset firstMid = _midpoint(first.offset, second.offset);
      final double firstW = _widthForPoint(
        point: first,
        baseWidth: baseWidth,
        brushType: BrushType.pencil,
        isEraser: false,
      );
      drawPencilSegment(
        start: first.offset,
        control: null,
        end: firstMid,
        width: firstW,
        pressure: first.pressure,
        segmentIndex: 0,
      );

      Offset prevMid = firstMid;
      for (int i = 1; i < count - 1; i++) {
        final StrokePoint control = points[i];
        final StrokePoint next = points[i + 1];
        final Offset nextMid = _midpoint(control.offset, next.offset);
        final double width = _widthForPoint(
          point: control,
          baseWidth: baseWidth,
          brushType: BrushType.pencil,
          isEraser: false,
        );
        drawPencilSegment(
          start: prevMid,
          control: control.offset,
          end: nextMid,
          width: width,
          pressure: control.pressure,
          segmentIndex: i,
        );
        prevMid = nextMid;
      }

      final StrokePoint last = points[count - 1];
      final double lastW = _widthForPoint(
        point: last,
        baseWidth: baseWidth,
        brushType: BrushType.pencil,
        isEraser: false,
      );
      drawPencilSegment(
        start: prevMid,
        control: null,
        end: last.offset,
        width: lastW,
        pressure: last.pressure,
        segmentIndex: count - 1,
      );
    }

    if (useOpacityLayer) {
      canvas.restore();
    }
  }

  double _pencilAlphaForPressure(double pressure) {
    final double clamped = pressure.isFinite ? pressure.clamp(0.0, 1.0) : 0.5;
    return (0.18 + (0.72 * clamped)).clamp(0.15, 0.90);
  }

  /// Draws deterministic micro-grain flecks around [center] to simulate
  /// graphite catching paper tooth without flickering across repaints.
  void _paintPencilGrainCluster({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required int seed,
    required Color color,
    required Paint paint,
  }) {
    if (radius < 0.6) {
      return;
    }
    paint.color = color;
    const int grainCount = 3;
    final double dotRadius = (radius * 0.24).clamp(0.4, 1.6);

    for (int k = 0; k < grainCount; k++) {
      final int hash = ((seed + 1) * 73856093) ^ ((k + 1) * 19349663);
      final double angle = (hash & 0xFF) / 255.0 * math.pi * 2.0;
      final double radial = (((hash >> 8) & 0xFF) / 255.0) * radius;
      final Offset pos = Offset(
        center.dx + (math.cos(angle) * radial),
        center.dy + (math.sin(angle) * radial),
      );
      canvas.drawCircle(pos, dotRadius, paint);
    }
  }

  void _paintBezierChain({
    required Canvas canvas,
    required List<StrokePoint> points,
    required double baseWidth,
    required BrushType brushType,
    required bool isEraser,
    required Paint paint,
  }) {
    final int count = points.length;

    if (count == 1) {
      final StrokePoint point = points[0];
      final double width = _widthForPoint(
        point: point,
        baseWidth: baseWidth,
        brushType: brushType,
        isEraser: isEraser,
      );
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(point.offset, width * 0.5, paint);
      return;
    }

    if (count == 2) {
      final StrokePoint p0 = points[0];
      final StrokePoint p1 = points[1];
      final double w0 = _widthForPoint(
        point: p0,
        baseWidth: baseWidth,
        brushType: brushType,
        isEraser: isEraser,
      );
      final double w1 = _widthForPoint(
        point: p1,
        baseWidth: baseWidth,
        brushType: brushType,
        isEraser: isEraser,
      );
      _drawVariableWidthLine(
        canvas: canvas,
        start: p0.offset,
        end: p1.offset,
        startWidth: w0,
        endWidth: w1,
        paint: paint,
      );
      return;
    }

    final Path segmentPath = Path();

    // First half-segment: P0 -> midpoint(P0, P1).
    final StrokePoint first = points[0];
    final StrokePoint second = points[1];
    final double wFirst = _widthForPoint(
      point: first,
      baseWidth: baseWidth,
      brushType: brushType,
      isEraser: isEraser,
    );
    final double wSecond = _widthForPoint(
      point: second,
      baseWidth: baseWidth,
      brushType: brushType,
      isEraser: isEraser,
    );
    final Offset firstMid = _midpoint(first.offset, second.offset);
    _drawVariableWidthLine(
      canvas: canvas,
      start: first.offset,
      end: firstMid,
      startWidth: wFirst,
      endWidth: (wFirst + wSecond) * 0.5,
      paint: paint,
    );

    // Interior C1-continuous quadratic Bézier segments:
    // midpoint(P[i-1], P[i]) -> control P[i] -> midpoint(P[i], P[i+1]).
    Offset prevMid = firstMid;
    double prevWidth = wFirst;
    double currWidth = wSecond;

    for (int i = 1; i < count - 1; i++) {
      final StrokePoint controlPoint = points[i];
      final StrokePoint nextPoint = points[i + 1];
      final double nextWidth = _widthForPoint(
        point: nextPoint,
        baseWidth: baseWidth,
        brushType: brushType,
        isEraser: isEraser,
      );
      final Offset nextMid = _midpoint(controlPoint.offset, nextPoint.offset);

      final double startWidth = (prevWidth + currWidth) * 0.5;
      final double endWidth = (currWidth + nextWidth) * 0.5;

      _drawVariableWidthQuadraticBezier(
        canvas: canvas,
        path: segmentPath,
        start: prevMid,
        control: controlPoint.offset,
        end: nextMid,
        startWidth: startWidth,
        controlWidth: currWidth,
        endWidth: endWidth,
        paint: paint,
      );

      prevMid = nextMid;
      prevWidth = currWidth;
      currWidth = nextWidth;
    }

    // Final half-segment: midpoint(P[n-2], P[n-1]) -> P[n-1].
    final StrokePoint last = points[count - 1];
    _drawVariableWidthLine(
      canvas: canvas,
      start: prevMid,
      end: last.offset,
      startWidth: (prevWidth + currWidth) * 0.5,
      endWidth: currWidth,
      paint: paint,
    );
  }

  Paint _createBasePaint({
    required Color color,
    required bool isEraser,
    required Color? eraserFallbackColor,
  }) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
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
      paint
        ..color = color
        ..blendMode = BlendMode.srcOver;
    }

    return paint;
  }

  double _widthForPoint({
    required StrokePoint point,
    required double baseWidth,
    required BrushType brushType,
    required bool isEraser,
  }) {
    return pressureNormalizer.resolveStrokeWidth(
      baseWidth: baseWidth,
      pressure: point.pressure,
      brushType: brushType,
      tilt: point.tilt,
      isEraser: isEraser,
    );
  }

  void _drawVariableWidthLine({
    required Canvas canvas,
    required Offset start,
    required Offset end,
    required double startWidth,
    required double endWidth,
    required Paint paint,
  }) {
    final double widthDelta = (endWidth - startWidth).abs();
    if (widthDelta <= _widthSubdivisionThreshold) {
      paint.strokeWidth = (startWidth + endWidth) * 0.5;
      canvas.drawLine(start, end, paint);
      return;
    }

    final int steps = (widthDelta / _widthSubdivisionThreshold)
        .ceil()
        .clamp(2, _maxSubdivisions);

    Offset previous = start;
    for (int step = 1; step <= steps; step++) {
      final double t = step / steps;
      final Offset current = Offset.lerp(start, end, t)!;
      final double midT = (step - 0.5) / steps;
      paint.strokeWidth = startWidth + ((endWidth - startWidth) * midT);
      canvas.drawLine(previous, current, paint);
      previous = current;
    }
  }

  /// Draws a quadratic Bézier curve `(start, control, end)` with smoothly
  /// varying stroke width using exact De Casteljau subdivision when needed.
  void _drawVariableWidthQuadraticBezier({
    required Canvas canvas,
    required Path path,
    required Offset start,
    required Offset control,
    required Offset end,
    required double startWidth,
    required double controlWidth,
    required double endWidth,
    required Paint paint,
  }) {
    final double maxDelta = _max3(
      (startWidth - controlWidth).abs(),
      (controlWidth - endWidth).abs(),
      (startWidth - endWidth).abs(),
    );

    if (maxDelta <= _widthSubdivisionThreshold) {
      paint.strokeWidth = (startWidth + (2.0 * controlWidth) + endWidth) * 0.25;
      path
        ..reset()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
      canvas.drawPath(path, paint);
      return;
    }

    final int steps = (maxDelta / _widthSubdivisionThreshold)
        .ceil()
        .clamp(2, _maxSubdivisions);

    Offset remStart = start;
    Offset remControl = control;
    final Offset remEnd = end;

    for (int step = 0; step < steps; step++) {
      final int remaining = steps - step;
      final double uMid = (step + 0.5) / steps;
      final double oneMinusU = 1.0 - uMid;
      // Quadratic Bernstein interpolation of stroke width along the curve.
      paint.strokeWidth =
          (oneMinusU * oneMinusU * startWidth) +
          (2.0 * oneMinusU * uMid * controlWidth) +
          (uMid * uMid * endWidth);

      if (remaining == 1) {
        path
          ..reset()
          ..moveTo(remStart.dx, remStart.dy)
          ..quadraticBezierTo(remControl.dx, remControl.dy, remEnd.dx, remEnd.dy);
        canvas.drawPath(path, paint);
        break;
      }

      // Split the remaining quadratic Bézier at t = 1 / remaining via De Casteljau.
      final double t = 1.0 / remaining;
      final Offset q0 = Offset.lerp(remStart, remControl, t)!;
      final Offset q1 = Offset.lerp(remControl, remEnd, t)!;
      final Offset splitPoint = Offset.lerp(q0, q1, t)!;

      path
        ..reset()
        ..moveTo(remStart.dx, remStart.dy)
        ..quadraticBezierTo(q0.dx, q0.dy, splitPoint.dx, splitPoint.dy);
      canvas.drawPath(path, paint);

      remStart = splitPoint;
      remControl = q1;
    }
  }

  static Offset _midpoint(Offset a, Offset b) {
    return Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
  }

  static double _max3(double a, double b, double c) {
    final double ab = a > b ? a : b;
    return ab > c ? ab : c;
  }
}

/// Paints all committed strokes and template layers in their exact z-order
/// (`DrawingLayer.order`) with per-layer opacity and isolated layer erasing.
///
/// Meant to be wrapped in its own [RepaintBoundary] so completed strokes and
/// templates stay cached during high-frequency active stylus movement.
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

  /// Optional per-layer `ui.Picture` cache avoiding Bézier re-tessellation on
  /// 120Hz zoom/pan frames.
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

        final bool useOpacityLayer = layer.opacity < 0.999;
        if (useOpacityLayer) {
          canvas.saveLayer(
            viewportRect,
            Paint()..color = Color.fromRGBO(0, 0, 0, layer.opacity),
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
          referenceImage: refImage,
        );
        canvas.restore();

        if (useOpacityLayer) {
          canvas.restore();
        }
        continue;
      }

      final List<Stroke>? layerStrokes = strokesByLayer[layer.id];
      if (layerStrokes == null || layerStrokes.isEmpty) {
        continue;
      }

      final bool hasEraser = layerStrokes.any((Stroke s) => s.isEraser);
      final bool needsSaveLayer = hasEraser || layer.opacity < 0.999;

      if (needsSaveLayer) {
        canvas.saveLayer(
          viewportRect,
          Paint()..color = Color.fromRGBO(0, 0, 0, layer.opacity),
        );
      }

      canvas.save();
      canvas.transform(matrix.storage);
      final CommittedPictureCache? cache = pictureCache;
      if (cache != null) {
        canvas.drawPicture(
          cache.getOrRecord(
            layerId: layer.id,
            strokes: layerStrokes,
            renderer: renderer,
          ),
        );
      } else {
        for (final Stroke stroke in layerStrokes) {
          renderer.paintStroke(canvas, stroke);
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
        oldDelegate.pictureCache != pictureCache ||
        oldDelegate.renderer != renderer ||
        oldDelegate.templateRenderer != templateRenderer;
  }
}

/// Paints only the currently active stroke from [controller].
///
/// Meant to be wrapped in its own [RepaintBoundary] above
/// [CommittedStrokesPainter] for smooth 120Hz+ stylus feedback.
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

  /// Controller providing the active stroke state.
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
      _paintActiveState(canvas, size, remote);
    }
    if (local != null) {
      _paintActiveState(canvas, size, local);
    }
  }

  void _paintActiveState(
    Canvas canvas,
    Size size,
    ActiveStrokeState active,
  ) {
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

    final bool useLayerOpacity = !active.isEraser && layerOpacity < 0.999;
    if (useLayerOpacity) {
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(0, 0, 0, layerOpacity),
      );
    }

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
      opacity: active.opacity,
      eraserFallbackColor: eraserPreviewColor,
    );

    canvas.restore();

    if (useLayerOpacity) {
      canvas.restore();
    }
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
