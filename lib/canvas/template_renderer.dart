import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show BoxFit, FittedSizes, applyBoxFit;

import '../models/canvas_template.dart';

/// Procedurally renders vector guide templates and imported reference images
/// directly onto a Flutter [ui.Canvas] without heavy bitmap assets.
class TemplateRenderer {
  /// Creates a [TemplateRenderer].
  const TemplateRenderer();

  /// Renders [template] in scene coordinates across [visibleSceneRect].
  ///
  /// [viewportSize] defines the base reference frame for centered templates
  /// (such as perspective vanishing point and reference images).
  /// [viewportScale] keeps hairline guides crisp regardless of zoom level.
  void paintTemplate({
    required ui.Canvas canvas,
    required ui.Rect visibleSceneRect,
    required ui.Size viewportSize,
    required CanvasTemplate template,
    double viewportScale = 1.0,
    ui.Image? referenceImage,
  }) {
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
        );
      case CanvasTemplateType.dotGrid:
        _paintDotGrid(
          canvas: canvas,
          rect: visibleSceneRect,
          spacing: template.spacing * 0.875,
          color: template.lineColor,
          scale: safeScale,
        );
      case CanvasTemplateType.calligraphy:
        _paintCalligraphy(
          canvas: canvas,
          rect: visibleSceneRect,
          rowHeight: template.spacing * 2.25,
          color: template.lineColor,
          scale: safeScale,
        );
      case CanvasTemplateType.isometric:
        _paintIsometric(
          canvas: canvas,
          rect: visibleSceneRect,
          spacing: template.spacing * 1.125,
          color: template.lineColor,
          scale: safeScale,
        );
      case CanvasTemplateType.perspective:
        _paintPerspective(
          canvas: canvas,
          rect: visibleSceneRect,
          viewportSize: viewportSize,
          color: template.lineColor,
          scale: safeScale,
        );
      case CanvasTemplateType.referenceImage:
        if (referenceImage != null) {
          _paintReferenceImage(
            canvas: canvas,
            viewportSize: viewportSize,
            image: referenceImage,
          );
        }
    }
  }

  /// Renders a crisp miniature preview of a vector [type] for UI thumbnails.
  void paintThumbnail(
    ui.Canvas canvas,
    ui.Size size,
    CanvasTemplateType type, {
    ui.Color lineColor = const ui.Color(0xFF64748B),
  }) {
    if (type == CanvasTemplateType.blank ||
        type == CanvasTemplateType.referenceImage) {
      return;
    }
    paintTemplate(
      canvas: canvas,
      visibleSceneRect: ui.Offset.zero & size,
      viewportSize: size,
      template: CanvasTemplate.vector(
        type,
        spacing: 12.0,
        lineColor: lineColor,
      ),
      viewportScale: 1.0,
    );
  }

  void _paintGrid({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double spacing,
    required ui.Color color,
    required double scale,
  }) {
    final ui.Paint minorPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.35)
      ..strokeWidth = 0.85 / scale
      ..style = ui.PaintingStyle.stroke;

    final ui.Paint majorPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.60)
      ..strokeWidth = 1.25 / scale
      ..style = ui.PaintingStyle.stroke;

    final int startCol = (rect.left / spacing).floor();
    final int endCol = (rect.right / spacing).ceil();
    final int startRow = (rect.top / spacing).floor();
    final int endRow = (rect.bottom / spacing).ceil();

    // Guard against extreme zoom-out drawing excessive lines.
    if ((endCol - startCol) > 400 || (endRow - startRow) > 400) {
      return;
    }

    for (int col = startCol; col <= endCol; col++) {
      final double x = col * spacing;
      final ui.Paint paint = col % 5 == 0 ? majorPaint : minorPaint;
      canvas.drawLine(ui.Offset(x, rect.top), ui.Offset(x, rect.bottom), paint);
    }

    for (int row = startRow; row <= endRow; row++) {
      final double y = row * spacing;
      final ui.Paint paint = row % 5 == 0 ? majorPaint : minorPaint;
      canvas.drawLine(ui.Offset(rect.left, y), ui.Offset(rect.right, y), paint);
    }
  }

  void _paintDotGrid({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double spacing,
    required ui.Color color,
    required double scale,
  }) {
    final int startCol = (rect.left / spacing).floor();
    final int endCol = (rect.right / spacing).ceil();
    final int startRow = (rect.top / spacing).floor();
    final int endRow = (rect.bottom / spacing).ceil();

    final int totalDots = (endCol - startCol + 1) * (endRow - startRow + 1);
    if (totalDots > 25000) {
      return;
    }

    final ui.Paint dotPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.65)
      ..style = ui.PaintingStyle.fill
      ..isAntiAlias = true;

    final double radius = (1.45 / math.sqrt(scale)).clamp(0.6, 2.2);

    for (int row = startRow; row <= endRow; row++) {
      final double y = row * spacing;
      for (int col = startCol; col <= endCol; col++) {
        canvas.drawCircle(ui.Offset(col * spacing, y), radius, dotPaint);
      }
    }
  }

  void _paintCalligraphy({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double rowHeight,
    required ui.Color color,
    required double scale,
  }) {
    final ui.Paint baselinePaint = ui.Paint()
      ..color = color.withValues(alpha: 0.68)
      ..strokeWidth = 1.15 / scale;

    final ui.Paint xHeightPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.45)
      ..strokeWidth = 0.85 / scale;

    final ui.Paint guidePaint = ui.Paint()
      ..color = color.withValues(alpha: 0.28)
      ..strokeWidth = 0.75 / scale;

    final ui.Paint slantPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.18)
      ..strokeWidth = 0.7 / scale;

    final int startRow = (rect.top / rowHeight).floor();
    final int endRow = (rect.bottom / rowHeight).ceil();
    if ((endRow - startRow) > 200) {
      return;
    }

    final double dashLength = 6.0 / scale;
    final double gapLength = 5.0 / scale;

    for (int row = startRow; row <= endRow; row++) {
      final double topY = row * rowHeight;
      final double ascenderY = topY + (rowHeight * 0.16);
      final double xHeightY = topY + (rowHeight * 0.42);
      final double baselineY = topY + (rowHeight * 0.72);
      final double descenderY = topY + (rowHeight * 0.92);

      // Ascender & descender subtle solid guides.
      canvas.drawLine(
        ui.Offset(rect.left, ascenderY),
        ui.Offset(rect.right, ascenderY),
        guidePaint,
      );
      canvas.drawLine(
        ui.Offset(rect.left, descenderY),
        ui.Offset(rect.right, descenderY),
        guidePaint,
      );

      // X-height dashed line.
      _drawDashedHorizontalLine(
        canvas: canvas,
        left: rect.left,
        right: rect.right,
        y: xHeightY,
        dashLength: dashLength,
        gapLength: gapLength,
        paint: xHeightPaint,
      );

      // Primary baseline.
      canvas.drawLine(
        ui.Offset(rect.left, baselineY),
        ui.Offset(rect.right, baselineY),
        baselinePaint,
      );
    }

    // Subtle 55° calligraphy slant guides.
    final double slantAngle = 55.0 * math.pi / 180.0;
    final double dxPerHeight = rect.height / math.tan(slantAngle);
    final double slantSpacing = rowHeight * 0.85;
    final int startSlant = ((rect.left - dxPerHeight) / slantSpacing).floor();
    final int endSlant = ((rect.right + dxPerHeight) / slantSpacing).ceil();
    if ((endSlant - startSlant) <= 220) {
      for (int i = startSlant; i <= endSlant; i++) {
        final double bottomX = i * slantSpacing;
        canvas.drawLine(
          ui.Offset(bottomX, rect.bottom),
          ui.Offset(bottomX + dxPerHeight, rect.top),
          slantPaint,
        );
      }
    }
  }

  void _paintIsometric({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required double spacing,
    required ui.Color color,
    required double scale,
  }) {
    final ui.Paint linePaint = ui.Paint()
      ..color = color.withValues(alpha: 0.42)
      ..strokeWidth = 0.85 / scale
      ..style = ui.PaintingStyle.stroke;

    // 30° / 150° / 90° isometric lattice.
    const double cos30 = 0.8660254037844386; // sqrt(3) / 2
    const double tan30 = 0.5773502691896257; // 1 / sqrt(3)
    final double colStep = spacing * cos30;

    final int startCol = (rect.left / colStep).floor();
    final int endCol = (rect.right / colStep).ceil();
    if ((endCol - startCol) <= 350) {
      for (int col = startCol; col <= endCol; col++) {
        final double x = col * colStep;
        canvas.drawLine(
          ui.Offset(x, rect.top),
          ui.Offset(x, rect.bottom),
          linePaint,
        );
      }
    }

    // Diagonal families: y = +tan(30°)*x + k*spacing and y = -tan(30°)*x + k*spacing.
    final double minC1 = rect.top - (tan30 * rect.right);
    final double maxC1 = rect.bottom - (tan30 * rect.left);
    final int startK1 = (minC1 / spacing).floor();
    final int endK1 = (maxC1 / spacing).ceil();
    if ((endK1 - startK1) <= 350) {
      for (int k = startK1; k <= endK1; k++) {
        final double intercept = k * spacing;
        final double yLeft = (tan30 * rect.left) + intercept;
        final double yRight = (tan30 * rect.right) + intercept;
        canvas.drawLine(
          ui.Offset(rect.left, yLeft),
          ui.Offset(rect.right, yRight),
          linePaint,
        );
      }
    }

    final double minC2 = rect.top + (tan30 * rect.left);
    final double maxC2 = rect.bottom + (tan30 * rect.right);
    final int startK2 = (minC2 / spacing).floor();
    final int endK2 = (maxC2 / spacing).ceil();
    if ((endK2 - startK2) <= 350) {
      for (int k = startK2; k <= endK2; k++) {
        final double intercept = k * spacing;
        final double yLeft = -(tan30 * rect.left) + intercept;
        final double yRight = -(tan30 * rect.right) + intercept;
        canvas.drawLine(
          ui.Offset(rect.left, yLeft),
          ui.Offset(rect.right, yRight),
          linePaint,
        );
      }
    }
  }

  void _paintPerspective({
    required ui.Canvas canvas,
    required ui.Rect rect,
    required ui.Size viewportSize,
    required ui.Color color,
    required double scale,
  }) {
    final ui.Offset vanishingPoint = ui.Offset(
      viewportSize.width * 0.5,
      viewportSize.height * 0.5,
    );

    final ui.Paint rayPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.42)
      ..strokeWidth = 0.9 / scale;

    final ui.Paint horizonPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.78)
      ..strokeWidth = 1.4 / scale;

    final ui.Paint vpPaint = ui.Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = ui.PaintingStyle.fill;

    // Max radius covering the entire visible scene rectangle.
    final double maxDx = math.max(
      (rect.left - vanishingPoint.dx).abs(),
      (rect.right - vanishingPoint.dx).abs(),
    );
    final double maxDy = math.max(
      (rect.top - vanishingPoint.dy).abs(),
      (rect.bottom - vanishingPoint.dy).abs(),
    );
    final double rayLength = math.sqrt((maxDx * maxDx) + (maxDy * maxDy)) + 32;

    // 24 radial perspective rays (every 15°).
    const int rayCount = 24;
    for (int i = 0; i < rayCount; i++) {
      if (i == 0 || i == rayCount ~/ 2) {
        continue; // Horizon drawn separately with stronger stroke.
      }
      final double angle = (i * 2.0 * math.pi) / rayCount;
      final ui.Offset target = ui.Offset(
        vanishingPoint.dx + (math.cos(angle) * rayLength),
        vanishingPoint.dy + (math.sin(angle) * rayLength),
      );
      canvas.drawLine(vanishingPoint, target, rayPaint);
    }

    // Horizon line spanning the visible width.
    canvas.drawLine(
      ui.Offset(rect.left, vanishingPoint.dy),
      ui.Offset(rect.right, vanishingPoint.dy),
      horizonPaint,
    );

    // Vanishing point marker.
    canvas.drawCircle(vanishingPoint, 4.0 / scale, vpPaint);
  }

  void _paintReferenceImage({
    required ui.Canvas canvas,
    required ui.Size viewportSize,
    required ui.Image image,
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
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  }

  void _drawDashedHorizontalLine({
    required ui.Canvas canvas,
    required double left,
    required double right,
    required double y,
    required double dashLength,
    required double gapLength,
    required ui.Paint paint,
  }) {
    final double step = dashLength + gapLength;
    if (step <= 0.0) {
      return;
    }
    double x = (left / step).floor() * step;
    while (x < right) {
      final double segStart = math.max(x, left);
      final double segEnd = math.min(x + dashLength, right);
      if (segEnd > segStart) {
        canvas.drawLine(ui.Offset(segStart, y), ui.Offset(segEnd, y), paint);
      }
      x += step;
    }
  }
}
