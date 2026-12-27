import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show BoxFit, FittedSizes, applyBoxFit;

import '../models/canvas_template.dart';

/// Procedurally renders vector guide templates and imported reference images
/// using batched single-[ui.Path] / [ui.PointMode.points] draw calls with zero
/// `saveLayer` allocations for high-refresh-rate Android tablets.
class TemplateRenderer {
  /// Creates a [TemplateRenderer].
  const TemplateRenderer();

  /// Renders [template] in scene coordinates across [visibleSceneRect].
  ///
  /// [opacity] (`0.0..1.0`) is baked directly into paint alpha so template
  /// layers never require offscreen `saveLayer` allocations.
  void paintTemplate({
    required ui.Canvas canvas,
    required ui.Rect visibleSceneRect,
    required ui.Size viewportSize,
    required CanvasTemplate template,
    double viewportScale = 1.0,
    double opacity = 1.0,
    ui.Image? referenceImage,
  }) {
    final double clampedOpacity = opacity.clamp(0.0, 1.0);
    if (clampedOpacity <= 0.0) {
      return;
    }

    final double safeScale = viewportScale > 0.05 ? viewportScale : 1.0;

    switch (template.type) {
      case CanvasTemplateType.blank:
        return;
      case CanvasTemplateType.grid:
        _paintGrid(
          canvas: canvas,
          rect: visibleSceneRect,
          spacing: template.spacing,
          color: template.lineColor,
          scale: safeScale,
          opacity: clampedOpacity,
        );
      case CanvasTemplateType.dotGrid:
        _paintDotGrid(
          canvas: canvas,
          rect: visibleSceneRect,
          spacing: template.spacing * 0.875,
          color: template.lineColor,
          scale: safeScale,
          opacity: clampedOpacity,
        );
      case CanvasTemplateType.calligraphy:
        _paintCalligraphy(
          canvas: canvas,
          rect: visibleSceneRect,
          rowHeight: template.spacing * 2.25,
          color: template.lineColor,
          scale: safeScale,
          opacity: clampedOpacity,
        );
      case CanvasTemplateType.isometric:
        _paintIsometric(
          canvas: canvas,
          rect: visibleSceneRect,
          spacing: template.spacing * 1.125,
          color: template.lineColor,
          scale: safeScale,
          opacity: clampedOpacity,
        );
      case CanvasTemplateType.perspective:
        _paintPerspective(
          canvas: canvas,
          rect: visibleSceneRect,
          viewportSize: viewportSize,
          color: template.lineColor,
          scale: safeScale,
          opacity: clampedOpacity,
        );
      case CanvasTemplateType.referenceImage:
        if (referenceImage != null) {
          _paintReferenceImage(
            canvas: canvas,
            viewportSize: viewportSize,
            image: referenceImage,
            opacity: clampedOpacity,
          );
        }
    }
  }

  void _paintGrid({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double spacing,
    required ui.Color color,
    required double scale,
    required double opacity,
  }) {
    final int startCol = (rect.left / spacing).floor();
    final int endCol = (rect.right / spacing).ceil();
    final int startRow = (rect.top / spacing).floor();
    final int endRow = (rect.bottom / spacing).ceil();

    if ((endCol - startCol) > 300 || (endRow - startRow) > 300) {
      return;
    }

    final ui.Path minorPath = ui.Path();
    final ui.Path majorPath = ui.Path();

    for (int col = startCol; col <= endCol; col++) {
      final double x = col * spacing;
      final ui.Path target = col % 5 == 0 ? majorPath : minorPath;
      target
        ..moveTo(x, rect.top)
        ..lineTo(x, rect.bottom);
    }

    for (int row = startRow; row <= endRow; row++) {
      final double y = row * spacing;
      final ui.Path target = row % 5 == 0 ? majorPath : minorPath;
      target
        ..moveTo(rect.left, y)
        ..lineTo(rect.right, y);
    }

    canvas.drawPath(
      minorPath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.35 * opacity)
        ..strokeWidth = 0.85 / scale
        ..style = ui.PaintingStyle.stroke,
    );
    canvas.drawPath(
      majorPath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.60 * opacity)
        ..strokeWidth = 1.25 / scale
        ..style = ui.PaintingStyle.stroke,
    );
  }

  void _paintDotGrid({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double spacing,
    required ui.Color color,
    required double scale,
    required double opacity,
  }) {
    final int startCol = (rect.left / spacing).floor();
    final int endCol = (rect.right / spacing).ceil();
    final int startRow = (rect.top / spacing).floor();
    final int endRow = (rect.bottom / spacing).ceil();

    final int cols = endCol - startCol + 1;
    final int rows = endRow - startRow + 1;
    if (cols <= 0 || rows <= 0 || (cols * rows) > 12000) {
      return;
    }

    final List<ui.Offset> points = <ui.Offset>[];
    for (int row = startRow; row <= endRow; row++) {
      final double y = row * spacing;
      for (int col = startCol; col <= endCol; col++) {
        points.add(ui.Offset(col * spacing, y));
      }
    }

    final double diameter = (2.8 / math.sqrt(scale)).clamp(1.2, 4.4);
    final ui.Paint dotPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.65 * opacity)
      ..strokeWidth = diameter
      ..strokeCap = ui.StrokeCap.round
      ..isAntiAlias = true;

    canvas.drawPoints(ui.PointMode.points, points, dotPaint);
  }

  void _paintCalligraphy({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double rowHeight,
    required ui.Color color,
    required double scale,
    required double opacity,
  }) {
    final int startRow = (rect.top / rowHeight).floor();
    final int endRow = (rect.bottom / rowHeight).ceil();
    if ((endRow - startRow) > 160) {
      return;
    }

    final ui.Path baselinePath = ui.Path();
    final ui.Path xHeightPath = ui.Path();
    final ui.Path guidePath = ui.Path();
    final ui.Path slantPath = ui.Path();

    final double dashLength = 8.0 / scale;
    final double gapLength = 6.0 / scale;
    final double dashStep = dashLength + gapLength;

    for (int row = startRow; row <= endRow; row++) {
      final double topY = row * rowHeight;
      final double ascenderY = topY + (rowHeight * 0.16);
      final double xHeightY = topY + (rowHeight * 0.42);
      final double baselineY = topY + (rowHeight * 0.72);
      final double descenderY = topY + (rowHeight * 0.92);

      guidePath
        ..moveTo(rect.left, ascenderY)
        ..lineTo(rect.right, ascenderY)
        ..moveTo(rect.left, descenderY)
        ..lineTo(rect.right, descenderY);

      baselinePath
        ..moveTo(rect.left, baselineY)
        ..lineTo(rect.right, baselineY);

      if (dashStep > 0.0) {
        double x = (rect.left / dashStep).floor() * dashStep;
        int guard = 0;
        while (x < rect.right && guard < 400) {
          final double segStart = math.max(x, rect.left);
          final double segEnd = math.min(x + dashLength, rect.right);
          if (segEnd > segStart) {
            xHeightPath
              ..moveTo(segStart, xHeightY)
              ..lineTo(segEnd, xHeightY);
          }
          x += dashStep;
          guard++;
        }
      }
    }

    // Subtle 55° calligraphy slant guides.
    final double slantAngle = 55.0 * math.pi / 180.0;
    final double dxPerHeight = rect.height / math.tan(slantAngle);
    final double slantSpacing = rowHeight * 0.85;
    final int startSlant = ((rect.left - dxPerHeight) / slantSpacing).floor();
    final int endSlant = ((rect.right + dxPerHeight) / slantSpacing).ceil();
    if ((endSlant - startSlant) <= 180) {
      for (int i = startSlant; i <= endSlant; i++) {
        final double bottomX = i * slantSpacing;
        slantPath
          ..moveTo(bottomX, rect.bottom)
          ..lineTo(bottomX + dxPerHeight, rect.top);
      }
    }

    canvas.drawPath(
      slantPath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.18 * opacity)
        ..strokeWidth = 0.7 / scale
        ..style = ui.PaintingStyle.stroke,
    );
    canvas.drawPath(
      guidePath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.28 * opacity)
        ..strokeWidth = 0.75 / scale
        ..style = ui.PaintingStyle.stroke,
    );
    canvas.drawPath(
      xHeightPath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.45 * opacity)
        ..strokeWidth = 0.85 / scale
        ..style = ui.PaintingStyle.stroke,
    );
    canvas.drawPath(
      baselinePath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.68 * opacity)
        ..strokeWidth = 1.15 / scale
        ..style = ui.PaintingStyle.stroke,
    );
  }

  void _paintIsometric({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double spacing,
    required ui.Color color,
    required double scale,
    required double opacity,
  }) {
    const double cos30 = 0.8660254037844386; // sqrt(3) / 2
    const double tan30 = 0.5773502691896257; // 1 / sqrt(3)
    final double colStep = spacing * cos30;

    final ui.Path path = ui.Path();

    final int startCol = (rect.left / colStep).floor();
    final int endCol = (rect.right / colStep).ceil();
    if ((endCol - startCol) <= 280) {
      for (int col = startCol; col <= endCol; col++) {
        final double x = col * colStep;
        path
          ..moveTo(x, rect.top)
          ..lineTo(x, rect.bottom);
      }
    }

    final double minC1 = rect.top - (tan30 * rect.right);
    final double maxC1 = rect.bottom - (tan30 * rect.left);
    final int startK1 = (minC1 / spacing).floor();
    final int endK1 = (maxC1 / spacing).ceil();
    if ((endK1 - startK1) <= 280) {
      for (int k = startK1; k <= endK1; k++) {
        final double intercept = k * spacing;
        path
          ..moveTo(rect.left, (tan30 * rect.left) + intercept)
          ..lineTo(rect.right, (tan30 * rect.right) + intercept);
      }
    }

    final double minC2 = rect.top + (tan30 * rect.left);
    final double maxC2 = rect.bottom + (tan30 * rect.right);
    final int startK2 = (minC2 / spacing).floor();
    final int endK2 = (maxC2 / spacing).ceil();
    if ((endK2 - startK2) <= 280) {
      for (int k = startK2; k <= endK2; k++) {
        final double intercept = k * spacing;
        path
          ..moveTo(rect.left, -(tan30 * rect.left) + intercept)
          ..lineTo(rect.right, -(tan30 * rect.right) + intercept);
      }
    }

    canvas.drawPath(
      path,
      ui.Paint()
        ..color = color.withValues(alpha: 0.42 * opacity)
        ..strokeWidth = 0.85 / scale
        ..style = ui.PaintingStyle.stroke,
    );
  }

  void _paintPerspective({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required ui.Size viewportSize,
    required ui.Color color,
    required double scale,
    required double opacity,
  }) {
    final ui.Offset vanishingPoint = ui.Offset(
      viewportSize.width * 0.5,
      viewportSize.height * 0.5,
    );

    final double maxDx = math.max(
      (rect.left - vanishingPoint.dx).abs(),
      (rect.right - vanishingPoint.dx).abs(),
    );
    final double maxDy = math.max(
      (rect.top - vanishingPoint.dy).abs(),
      (rect.bottom - vanishingPoint.dy).abs(),
    );
    final double rayLength = math.sqrt((maxDx * maxDx) + (maxDy * maxDy)) + 32;

    final ui.Path raysPath = ui.Path();
    const int rayCount = 24;
    for (int i = 0; i < rayCount; i++) {
      if (i == 0 || i == rayCount ~/ 2) {
        continue;
      }
      final double angle = (i * 2.0 * math.pi) / rayCount;
      raysPath
        ..moveTo(vanishingPoint.dx, vanishingPoint.dy)
        ..lineTo(
          vanishingPoint.dx + (math.cos(angle) * rayLength),
          vanishingPoint.dy + (math.sin(angle) * rayLength),
        );
    }

    canvas.drawPath(
      raysPath,
      ui.Paint()
        ..color = color.withValues(alpha: 0.42 * opacity)
        ..strokeWidth = 0.9 / scale
        ..style = ui.PaintingStyle.stroke,
    );

    canvas.drawLine(
      ui.Offset(rect.left, vanishingPoint.dy),
      ui.Offset(rect.right, vanishingPoint.dy),
      ui.Paint()
        ..color = color.withValues(alpha: 0.78 * opacity)
        ..strokeWidth = 1.4 / scale,
    );

    canvas.drawCircle(
      vanishingPoint,
      4.0 / scale,
      ui.Paint()
        ..color = color.withValues(alpha: 0.85 * opacity)
        ..style = ui.PaintingStyle.fill,
    );
  }

  void _paintReferenceImage({
    required ui.Canvas canvas,
    required ui.Size viewportSize,
    required ui.Image image,
    required double opacity,
  }) {
    final ui.Size imageSize = ui.Size(
      image.width.toDouble(),
      image.height.toDouble(),
    );
    if (imageSize.isEmpty || viewportSize.isEmpty) {
      return;
    }

    final FittedSizes fitted = applyBoxFit(
      BoxFit.contain,
      imageSize,
      viewportSize,
    );
    final ui.Rect srcRect = ui.Offset.zero & imageSize;
    final ui.Rect dstRect = ui.Rect.fromCenter(
      center: ui.Offset(viewportSize.width * 0.5, viewportSize.height * 0.5),
      width: fitted.destination.width,
      height: fitted.destination.height,
    );

    canvas.drawImageRect(
      image,
      srcRect,
      dstRect,
      ui.Paint()
        ..color = ui.Color.fromRGBO(0, 0, 0, opacity)
        ..filterQuality = ui.FilterQuality.medium,
    );
  }
}
