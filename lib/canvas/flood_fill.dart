import 'dart:isolate' show Isolate;
import 'dart:math' as math;
import 'dart:typed_data' show Int32List, Uint8List;

import 'package:flutter/foundation.dart' show immutable;

/// Isolate-safe input payload for [scanlineFloodFill].
@immutable
class FloodFillRequest {
  /// Creates a [FloodFillRequest].
  const FloodFillRequest({
    required this.referenceRgba,
    required this.width,
    required this.height,
    required this.seedX,
    required this.seedY,
    required this.fillArgb,
    this.tolerance = 0.18,
    this.dilatePixels = 1,
  }) : assert(width > 0),
       assert(height > 0),
       assert(tolerance >= 0.0 && tolerance <= 1.0),
       assert(dilatePixels >= 0 && dilatePixels <= 3);

  /// Tightly packed RGBA8888 bytes of the reference raster image.
  final Uint8List referenceRgba;

  /// Width in pixels of [referenceRgba].
  final int width;

  /// Height in pixels of [referenceRgba].
  final int height;

  /// Horizontal seed pixel coordinate (`0..width-1`).
  final int seedX;

  /// Vertical seed pixel coordinate (`0..height-1`).
  final int seedY;

  /// 32-bit ARGB fill color (alpha channel respected).
  final int fillArgb;

  /// Normalized color matching tolerance (`0.0..1.0`).
  final double tolerance;

  /// Optional 1px edge dilation eliminating anti-aliased white fringes around
  /// Bézier stroke boundaries.
  final int dilatePixels;
}

/// Cropped RGBA8888 output of [scanlineFloodFill] covering only the dirty
/// bounding box of the filled region to minimize GPU texture upload memory.
@immutable
class FloodFillOutput {
  /// Creates a [FloodFillOutput].
  const FloodFillOutput({
    required this.rgba,
    required this.boundsX,
    required this.boundsY,
    required this.boundsWidth,
    required this.boundsHeight,
    required this.filledPixelCount,
  });

  /// Tightly packed RGBA8888 bytes of the cropped filled region.
  final Uint8List rgba;

  /// Left pixel offset in the reference image coordinate system.
  final int boundsX;

  /// Top pixel offset in the reference image coordinate system.
  final int boundsY;

  /// Cropped width in pixels.
  final int boundsWidth;

  /// Cropped height in pixels.
  final int boundsHeight;

  /// Total number of pixels filled.
  final int filledPixelCount;

  /// Whether at least one pixel was filled.
  bool get isNotEmpty => filledPixelCount > 0;
}

/// Executes [scanlineFloodFill] off the UI isolate using [Isolate.run] so
/// high-resolution tablets stay responsive at 120Hz.
Future<FloodFillOutput?> runFloodFillInIsolate(FloodFillRequest request) {
  return Isolate.run<FloodFillOutput?>(() => scanlineFloodFill(request));
}

/// Fast, non-recursive scanline flood fill over an RGBA8888 buffer.
///
/// Uses an integer span stack (`Int32List`) with zero per-pixel heap
/// allocations and returns a tightly cropped RGBA buffer containing only the
/// filled region (plus optional [FloodFillRequest.dilatePixels] anti-alias
/// fringe expansion).
FloodFillOutput? scanlineFloodFill(FloodFillRequest request) {
  final int width = request.width;
  final int height = request.height;
  final int seedX = request.seedX;
  final int seedY = request.seedY;

  if (seedX < 0 || seedX >= width || seedY < 0 || seedY >= height) {
    return null;
  }

  final Uint8List src = request.referenceRgba;
  final int pixelCount = width * height;
  if (src.length < pixelCount * 4) {
    return null;
  }

  final int seedByteOffset = ((seedY * width) + seedX) * 4;
  final int sr = src[seedByteOffset];
  final int sg = src[seedByteOffset + 1];
  final int sb = src[seedByteOffset + 2];
  final int sa = src[seedByteOffset + 3];

  final int fillA = (request.fillArgb >> 24) & 0xFF;
  final int fillR = (request.fillArgb >> 16) & 0xFF;
  final int fillG = (request.fillArgb >> 8) & 0xFF;
  final int fillB = request.fillArgb & 0xFF;

  // Tolerance mapped to per-channel max absolute difference (0..255).
  final int threshold = (request.tolerance.clamp(0.0, 1.0) * 255.0).round();

  bool matchesSeed(int pixelIdx) {
    final int o = pixelIdx * 4;
    final int dr = (src[o] - sr).abs();
    if (dr > threshold) return false;
    final int dg = (src[o + 1] - sg).abs();
    if (dg > threshold) return false;
    final int db = (src[o + 2] - sb).abs();
    if (db > threshold) return false;
    final int da = (src[o + 3] - sa).abs();
    return da <= threshold;
  }

  // `mask[i] == 1` for core filled pixels, `2` for dilated fringe pixels.
  final Uint8List mask = Uint8List(pixelCount);

  // Dynamic growable integer stack storing (x, y) pairs.
  Int32List stack = Int32List(math.max(1024, (width + height) * 4));
  int stackTop = 0;

  void push(int x, int y) {
    if (stackTop + 2 > stack.length) {
      final Int32List grown = Int32List(stack.length * 2);
      grown.setRange(0, stackTop, stack);
      stack = grown;
    }
    stack[stackTop++] = x;
    stack[stackTop++] = y;
  }

  push(seedX, seedY);

  int minX = width;
  int maxX = -1;
  int minY = height;
  int maxY = -1;
  int filledCount = 0;

  while (stackTop > 0) {
    final int y = stack[--stackTop];
    int x = stack[--stackTop];
    final int rowStart = y * width;

    if (mask[rowStart + x] != 0 || !matchesSeed(rowStart + x)) {
      continue;
    }

    // Walk left to span start.
    while (x > 0 &&
        mask[rowStart + x - 1] == 0 &&
        matchesSeed(rowStart + x - 1)) {
      x--;
    }

    bool spanAbove = false;
    bool spanBelow = false;

    // Walk right filling the span and queueing adjacent rows.
    while (x < width &&
        mask[rowStart + x] == 0 &&
        matchesSeed(rowStart + x)) {
      mask[rowStart + x] = 1;
      filledCount++;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;

      if (y > 0) {
        final int upIdx = (y - 1) * width + x;
        final bool upMatch = mask[upIdx] == 0 && matchesSeed(upIdx);
        if (!spanAbove && upMatch) {
          push(x, y - 1);
          spanAbove = true;
        } else if (spanAbove && !upMatch) {
          spanAbove = false;
        }
      }

      if (y < height - 1) {
        final int downIdx = (y + 1) * width + x;
        final bool downMatch = mask[downIdx] == 0 && matchesSeed(downIdx);
        if (!spanBelow && downMatch) {
          push(x, y + 1);
          spanBelow = true;
        } else if (spanBelow && !downMatch) {
          spanBelow = false;
        }
      }

      x++;
    }
  }

  if (filledCount == 0 || maxX < minX || maxY < minY) {
    return null;
  }

  // Optional 1px fringe dilation to eliminate white anti-aliased halos next to
  // stroke edges without leaking outside closed borders.
  if (request.dilatePixels > 0) {
    final int expandMinX = math.max(0, minX - request.dilatePixels);
    final int expandMaxX = math.min(width - 1, maxX + request.dilatePixels);
    final int expandMinY = math.max(0, minY - request.dilatePixels);
    final int expandMaxY = math.min(height - 1, maxY + request.dilatePixels);

    for (int pass = 0; pass < request.dilatePixels; pass++) {
      final int sourceTag = pass == 0 ? 1 : 2;
      final int nextTag = pass == 0 ? 2 : 3;
      for (int y = expandMinY; y <= expandMaxY; y++) {
        final int row = y * width;
        for (int x = expandMinX; x <= expandMaxX; x++) {
          final int idx = row + x;
          if (mask[idx] != 0) {
            continue;
          }
          final bool touchesFilled =
              (x > 0 && mask[idx - 1] == sourceTag) ||
              (x < width - 1 && mask[idx + 1] == sourceTag) ||
              (y > 0 && mask[idx - width] == sourceTag) ||
              (y < height - 1 && mask[idx + width] == sourceTag);
          if (touchesFilled) {
            mask[idx] = nextTag;
            filledCount++;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
    }
  }

  final int outWidth = maxX - minX + 1;
  final int outHeight = maxY - minY + 1;
  final Uint8List outRgba = Uint8List(outWidth * outHeight * 4);

  for (int y = minY; y <= maxY; y++) {
    final int srcRow = y * width;
    final int dstRow = (y - minY) * outWidth;
    for (int x = minX; x <= maxX; x++) {
      if (mask[srcRow + x] != 0) {
        final int dstOffset = (dstRow + (x - minX)) * 4;
        outRgba[dstOffset] = fillR;
        outRgba[dstOffset + 1] = fillG;
        outRgba[dstOffset + 2] = fillB;
        outRgba[dstOffset + 3] = fillA;
      }
    }
  }

  return FloodFillOutput(
    rgba: outRgba,
    boundsX: minX,
    boundsY: minY,
    boundsWidth: outWidth,
    boundsHeight: outHeight,
    filledPixelCount: filledCount,
  );
}
