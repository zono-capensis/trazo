import 'dart:math' as math;
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/widgets.dart' show Matrix4, MatrixUtils;
import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/flood_fill.dart';
import 'package:trazo/canvas/viewport_math.dart';

/// Builds a solid RGBA8888 pixel buffer initialized to [bgR, bgG, bgB, bgA].
Uint8List _createBuffer(
  int width,
  int height, {
  int r = 255,
  int g = 255,
  int b = 255,
  int a = 255,
}) {
  final Uint8List data = Uint8List(width * height * 4);
  for (int i = 0; i < width * height; i++) {
    final int o = i * 4;
    data[o] = r;
    data[o + 1] = g;
    data[o + 2] = b;
    data[o + 3] = a;
  }
  return data;
}

void _setPixel(
  Uint8List data,
  int width,
  int x,
  int y,
  int r,
  int g,
  int b,
  int a,
) {
  final int o = ((y * width) + x) * 4;
  data[o] = r;
  data[o + 1] = g;
  data[o + 2] = b;
  data[o + 3] = a;
}

/// Draws a 1px closed dark border rectangle from `(left, top)` to
/// `(right, bottom)` inclusive.
void _drawClosedBorder(
  Uint8List data,
  int width, {
  required int left,
  required int top,
  required int right,
  required int bottom,
}) {
  for (int x = left; x <= right; x++) {
    _setPixel(data, width, x, top, 20, 20, 20, 255);
    _setPixel(data, width, x, bottom, 20, 20, 20, 255);
  }
  for (int y = top; y <= bottom; y++) {
    _setPixel(data, width, left, y, 20, 20, 20, 255);
    _setPixel(data, width, right, y, 20, 20, 20, 255);
  }
}

bool _isFilledInOutput(FloodFillOutput output, int x, int y) {
  if (x < output.boundsX ||
      x >= output.boundsX + output.boundsWidth ||
      y < output.boundsY ||
      y >= output.boundsY + output.boundsHeight) {
    return false;
  }
  final int localX = x - output.boundsX;
  final int localY = y - output.boundsY;
  final int alphaOffset = ((localY * output.boundsWidth) + localX) * 4 + 3;
  return output.rgba[alphaOffset] > 0;
}

void main() {
  group('scanlineFloodFill', () {
    test('fills closed interior region completely without leaking outside border', () {
      const int width = 32;
      const int height = 32;
      final Uint8List buffer = _createBuffer(width, height);

      // Closed box: border at x=8..23, y=8..23; interior is x=9..22, y=9..22 (14x14 = 196 px).
      _drawClosedBorder(
        buffer,
        width,
        left: 8,
        top: 8,
        right: 23,
        bottom: 23,
      );

      final FloodFillOutput? output = scanlineFloodFill(
        FloodFillRequest(
          referenceRgba: buffer,
          width: width,
          height: height,
          seedX: 15,
          seedY: 15,
          fillArgb: 0xFF2563EB,
          tolerance: 0.1,
          dilatePixels: 0,
        ),
      );

      expect(output, isNotNull);
      expect(output!.boundsX, equals(9));
      expect(output.boundsY, equals(9));
      expect(output.boundsWidth, equals(14));
      expect(output.boundsHeight, equals(14));
      expect(output.filledPixelCount, equals(14 * 14));

      // Every interior pixel must be filled with exact RGB(0x25, 0x63, 0xEB).
      for (int y = 9; y <= 22; y++) {
        for (int x = 9; x <= 22; x++) {
          expect(_isFilledInOutput(output, x, y), isTrue);
        }
      }
      expect(output.rgba[0], equals(0x25));
      expect(output.rgba[1], equals(0x63));
      expect(output.rgba[2], equals(0xEB));
      expect(output.rgba[3], equals(0xFF));

      // Border and exterior pixels must NOT be filled.
      expect(_isFilledInOutput(output, 8, 15), isFalse);
      expect(_isFilledInOutput(output, 23, 15), isFalse);
      expect(_isFilledInOutput(output, 0, 0), isFalse);
      expect(_isFilledInOutput(output, 30, 30), isFalse);
    });

    test('dilatePixels expands 1px onto anti-aliased border without leaking outside', () {
      const int width = 32;
      const int height = 32;
      final Uint8List buffer = _createBuffer(width, height);
      _drawClosedBorder(
        buffer,
        width,
        left: 8,
        top: 8,
        right: 23,
        bottom: 23,
      );

      final FloodFillOutput? output = scanlineFloodFill(
        FloodFillRequest(
          referenceRgba: buffer,
          width: width,
          height: height,
          seedX: 15,
          seedY: 15,
          fillArgb: 0xFF16A34A,
          tolerance: 0.1,
          dilatePixels: 1,
        ),
      );

      expect(output, isNotNull);
      // 1px dilation covers border edge (8..23) but NEVER leaks to exterior (7 or 24).
      expect(output!.boundsX, equals(8));
      expect(output.boundsY, equals(8));
      expect(output.boundsWidth, equals(16));
      expect(output.boundsHeight, equals(16));
      expect(_isFilledInOutput(output, 8, 15), isTrue);
      expect(_isFilledInOutput(output, 7, 15), isFalse);
      expect(_isFilledInOutput(output, 24, 15), isFalse);
      expect(_isFilledInOutput(output, 0, 0), isFalse);
    });

    test('respects color tolerance threshold for shaded pixels', () {
      const int width = 20;
      const int height = 20;
      final Uint8List buffer = _createBuffer(width, height);
      _drawClosedBorder(
        buffer,
        width,
        left: 2,
        top: 2,
        right: 17,
        bottom: 17,
      );

      // Paint a lightly shaded band inside the box (diff ~30 per channel vs 255).
      for (int y = 3; y <= 16; y++) {
        _setPixel(buffer, width, 10, y, 225, 225, 225, 255);
      }

      // Low tolerance (~5% = 13/255) stops at the shaded divider at x=10.
      final FloodFillOutput? strictFill = scanlineFloodFill(
        FloodFillRequest(
          referenceRgba: buffer,
          width: width,
          height: height,
          seedX: 5,
          seedY: 10,
          fillArgb: 0xFFDC2626,
          tolerance: 0.05,
          dilatePixels: 0,
        ),
      );
      expect(strictFill, isNotNull);
      expect(_isFilledInOutput(strictFill!, 5, 10), isTrue);
      expect(_isFilledInOutput(strictFill, 14, 10), isFalse);

      // Higher tolerance (~20% = 51/255) crosses the lightly shaded band
      // while still stopping at the dark border (diff = 235).
      final FloodFillOutput? tolerantFill = scanlineFloodFill(
        FloodFillRequest(
          referenceRgba: buffer,
          width: width,
          height: height,
          seedX: 5,
          seedY: 10,
          fillArgb: 0xFFDC2626,
          tolerance: 0.20,
          dilatePixels: 0,
        ),
      );
      expect(tolerantFill, isNotNull);
      expect(_isFilledInOutput(tolerantFill!, 5, 10), isTrue);
      expect(_isFilledInOutput(tolerantFill, 14, 10), isTrue);
      expect(_isFilledInOutput(tolerantFill, 0, 0), isFalse);
    });

    test('executes cleanly off-thread via runFloodFillInIsolate', () async {
      const int width = 24;
      const int height = 24;
      final Uint8List buffer = _createBuffer(width, height);
      _drawClosedBorder(
        buffer,
        width,
        left: 4,
        top: 4,
        right: 19,
        bottom: 19,
      );

      final FloodFillOutput? output = await runFloodFillInIsolate(
        FloodFillRequest(
          referenceRgba: buffer,
          width: width,
          height: height,
          seedX: 12,
          seedY: 12,
          fillArgb: 0xFF9333EA,
          tolerance: 0.15,
          dilatePixels: 0,
        ),
      );

      expect(output, isNotNull);
      expect(output!.filledPixelCount, equals(14 * 14));
      expect(_isFilledInOutput(output, 12, 12), isTrue);
      expect(_isFilledInOutput(output, 1, 1), isFalse);
    });

    test('returns null for out-of-bounds seed coordinates', () {
      final Uint8List buffer = _createBuffer(8, 8);
      final FloodFillOutput? output = scanlineFloodFill(
        FloodFillRequest(
          referenceRgba: buffer,
          width: 8,
          height: 8,
          seedX: -1,
          seedY: 4,
          fillArgb: 0xFF000000,
        ),
      );
      expect(output, isNull);
    });
  });

  group('FloodFillCoordinateMapper (screen -> canvas -> seed under rotation & zoom)', () {
    test('maps screen tap accurately back to identity canvas seed at 45° rotation and 2x zoom', () {
      const Rect canvasBounds = Rect.fromLTWH(0, 0, 800, 600);
      const Offset pivot = Offset(400, 300);

      // Build viewport matrix with 45° rotation, 2.0x zoom, and (+65, -40) pan.
      final Matrix4 viewportMatrix = ViewportMath.composeTransform(
        currentMatrix: Matrix4.identity(),
        previousFocal: pivot,
        currentFocal: pivot + const Offset(65, -40),
        scaleFactor: 2.0,
        rotationDeltaRadians: math.pi / 4.0, // 45°
        minScale: 0.5,
        maxScale: 5.0,
      );

      // Suppose a closed reference shape sits around canvas point (260, 190).
      const Offset trueCanvasPoint = Offset(260, 190);
      // Forward-project into rotated/zoomed screen coordinates (where user taps).
      final Offset screenTap = MatrixUtils.transformPoint(
        viewportMatrix,
        trueCanvasPoint,
      );
      expect(screenTap, isNot(equals(trueCanvasPoint)));

      // Inverse-map screen tap -> canvas -> raster seed pixel.
      final FloodFillSeedMapping? mapping =
          FloodFillCoordinateMapper.mapScreenPointToSeed(
            screenPoint: screenTap,
            viewportMatrix: viewportMatrix,
            canvasBounds: canvasBounds,
          );

      expect(mapping, isNotNull);
      expect(mapping!.canvasPoint.dx, closeTo(trueCanvasPoint.dx, 1e-4));
      expect(mapping.canvasPoint.dy, closeTo(trueCanvasPoint.dy, 1e-4));
      expect(mapping.rasterScale, equals(1.0));
      expect(mapping.seedX, equals(260));
      expect(mapping.seedY, equals(190));

      // End-to-end check: run scanlineFloodFill on a pure identity-space raster
      // containing a closed box at (240..280, 170..210) -> fills exact box!
      const int w = 64;
      const int h = 64;
      final Uint8List identityRaster = _createBuffer(w, h);
      _drawClosedBorder(
        identityRaster,
        w,
        left: 20,
        top: 16,
        right: 40,
        bottom: 36,
      );

      final Matrix4 rotated43 = ViewportMath.composeTransform(
        currentMatrix: Matrix4.identity(),
        previousFocal: const Offset(32, 32),
        currentFocal: const Offset(48, 22),
        scaleFactor: 1.75,
        rotationDeltaRadians: 43.0 * math.pi / 180.0,
        minScale: 0.5,
        maxScale: 5.0,
      );
      const Offset boxInteriorCanvas = Offset(30, 26);
      final Offset rotatedScreenTap = MatrixUtils.transformPoint(
        rotated43,
        boxInteriorCanvas,
      );

      final FloodFillSeedMapping? boxMapping =
          FloodFillCoordinateMapper.mapScreenPointToSeed(
            screenPoint: rotatedScreenTap,
            viewportMatrix: rotated43,
            canvasBounds: const Rect.fromLTWH(0, 0, 64, 64),
          );
      expect(boxMapping, isNotNull);

      final FloodFillOutput? fillOut = scanlineFloodFill(
        FloodFillRequest(
          referenceRgba: identityRaster,
          width: boxMapping!.rasterWidth,
          height: boxMapping.rasterHeight,
          seedX: boxMapping.seedX,
          seedY: boxMapping.seedY,
          fillArgb: 0xFF16A34A,
          tolerance: 0.1,
          dilatePixels: 0,
        ),
      );
      expect(fillOut, isNotNull);
      final Rect mappedCanvasRect = boxMapping.mapOutputToCanvasRect(fillOut!);
      // Interior of border (20..40, 16..36) is exactly (21..39, 17..35) -> 19x19.
      expect(mappedCanvasRect.left, closeTo(21.0, 1e-4));
      expect(mappedCanvasRect.top, closeTo(17.0, 1e-4));
      expect(mappedCanvasRect.width, closeTo(19.0, 1e-4));
      expect(mappedCanvasRect.height, closeTo(19.0, 1e-4));
    });

    test('handles high-DPI tablet downscaling and non-zero canvas origin cleanly', () {
      const Rect largeBounds = Rect.fromLTWH(-200, -100, 2560, 1600);
      final Matrix4 matrix = ViewportMath.composeTransform(
        currentMatrix: Matrix4.identity(),
        previousFocal: const Offset(600, 400),
        currentFocal: const Offset(640, 380),
        scaleFactor: 1.5,
        rotationDeltaRadians: -60.0 * math.pi / 180.0,
        minScale: 0.5,
        maxScale: 5.0,
      );

      const Offset targetCanvas = Offset(1080, 700);
      final Offset screenTap = MatrixUtils.transformPoint(matrix, targetCanvas);

      final FloodFillSeedMapping? mapping =
          FloodFillCoordinateMapper.mapScreenPointToSeed(
            screenPoint: screenTap,
            viewportMatrix: matrix,
            canvasBounds: largeBounds,
            maxRasterDimension: 1280.0,
          );

      expect(mapping, isNotNull);
      expect(mapping!.rasterScale, closeTo(0.5, 1e-6));
      expect(mapping.rasterWidth, equals(1280));
      expect(mapping.rasterHeight, equals(800));
      // (1080 - (-200)) * 0.5 = 640, (700 - (-100)) * 0.5 = 400.
      expect(mapping.seedX, equals(640));
      expect(mapping.seedY, equals(400));

      // Out-of-bounds rotated tap returns null safely.
      final Offset outsideScreen = MatrixUtils.transformPoint(
        matrix,
        const Offset(-500, -500),
      );
      expect(
        FloodFillCoordinateMapper.mapScreenPointToSeed(
          screenPoint: outsideScreen,
          viewportMatrix: matrix,
          canvasBounds: largeBounds,
        ),
        isNull,
      );
    });
  });
}
