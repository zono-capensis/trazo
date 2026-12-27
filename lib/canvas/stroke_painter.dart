import 'dart:ui' show BlendMode, Canvas, Color, Offset, Paint, PaintingStyle, Path, Size, StrokeCap, StrokeJoin;

import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter/rendering.dart' show CustomPainter;
import 'package:flutter/widgets.dart' show TransformationController;

import '../models/stroke.dart';
import '../models/stroke_point.dart';
import 'drawing_controller.dart';
import 'pressure_normalizer.dart';

/// Renders [Stroke]s using C1-continuous midpoint quadratic Bézier curves with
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
      isEraser: stroke.isEraser,
      eraserFallbackColor: eraserFallbackColor,
    );
  }

  /// Paints raw stroke point data onto [canvas].
  ///
  /// When [isEraser] is true:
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
    required bool isEraser,
    Color? eraserFallbackColor,
  }) {
    final int count = points.length;
    if (count == 0) {
      return;
    }

    final Paint paint = _createBasePaint(
      color: color,
      isEraser: isEraser,
      eraserFallbackColor: eraserFallbackColor,
    );

    if (count == 1) {
      final StrokePoint point = points[0];
      final double width = _widthForPoint(
        point: point,
        baseWidth: baseWidth,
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
        isEraser: isEraser,
      );
      final double w1 = _widthForPoint(
        point: p1,
        baseWidth: baseWidth,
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
      isEraser: isEraser,
    );
    final double wSecond = _widthForPoint(
      point: second,
      baseWidth: baseWidth,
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
    required bool isEraser,
  }) {
    return pressureNormalizer.resolveStrokeWidth(
      baseWidth: baseWidth,
      pressure: point.pressure,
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

/// Paints all committed strokes from [controller].
///
/// Meant to be wrapped in its own [RepaintBoundary] so completed strokes are
/// cached and not repainted during high-frequency active stylus movement.
class CommittedStrokesPainter extends CustomPainter {
  /// Creates a [CommittedStrokesPainter].
  CommittedStrokesPainter({
    required this.controller,
    this.transformationController,
    this.renderer = const StrokeRenderer(),
  }) : super(
         repaint: transformationController == null
             ? controller.committedListenable
             : Listenable.merge(<Listenable>[
                 controller.committedListenable,
                 transformationController,
               ]),
       );

  /// Controller providing the list of committed strokes.
  final DrawingController controller;

  /// Optional viewport transform applied before painting scene-space strokes.
  final TransformationController? transformationController;

  /// Renderer used to draw each stroke.
  final StrokeRenderer renderer;

  @override
  void paint(Canvas canvas, Size size) {
    final List<Stroke> strokes = controller.strokes;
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
        oldDelegate.renderer != renderer;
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
    this.renderer = const StrokeRenderer(),
  }) : super(
         repaint: transformationController == null
             ? controller.activeStrokeListenable
             : Listenable.merge(<Listenable>[
                 controller.activeStrokeListenable,
                 transformationController,
               ]),
       );

  /// Controller providing the active stroke state.
  final DrawingController controller;

  /// Canvas background color used to preview live erasing over committed ink.
  final Color backgroundColor;

  /// Optional viewport transform applied before painting scene-space strokes.
  final TransformationController? transformationController;

  /// Renderer used to draw the active stroke.
  final StrokeRenderer renderer;

  @override
  void paint(Canvas canvas, Size size) {
    final ActiveStrokeState? active = controller.activeStrokeState;
    if (active == null) {
      return;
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
      isEraser: active.isEraser,
      eraserFallbackColor: active.isEraser ? backgroundColor : null,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ActiveStrokePainter oldDelegate) {
    return oldDelegate.controller != controller ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.transformationController != transformationController ||
        oldDelegate.renderer != renderer;
  }
}
