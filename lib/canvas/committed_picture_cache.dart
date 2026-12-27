import 'dart:ui' as ui;

import '../models/fill_operation.dart';
import '../models/stroke.dart';
import 'fill_image_cache.dart';
import 'stroke_painter.dart';

class _CachedLayerPicture {
  _CachedLayerPicture({required this.signature, required this.picture});

  final int signature;
  final ui.Picture picture;
}

/// Caches finalized per-layer strokes and flood fills as GPU-ready [ui.Picture]
/// display lists, strictly disposing old [ui.Picture] handles on invalidation
/// or disposal.
class CommittedPictureCache {
  final Map<String, _CachedLayerPicture> _cache =
      <String, _CachedLayerPicture>{};

  /// Returns a cached [ui.Picture] for [layerId] containing all [strokes] and
  /// [fills] rendered in chronological order with [layerOpacity].
  ui.Picture getOrRecord({
    required String layerId,
    required List<Stroke> strokes,
    List<FillOperation> fills = const <FillOperation>[],
    FillImageCache? fillImageCache,
    required double layerOpacity,
    required StrokeRenderer renderer,
  }) {
    final int signature = _computeSignature(
      strokes: strokes,
      fills: fills,
      fillImageCache: fillImageCache,
      layerOpacity: layerOpacity,
    );
    final _CachedLayerPicture? existing = _cache[layerId];
    if (existing != null && existing.signature == signature) {
      return existing.picture;
    }

    existing?.picture.dispose();

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas recordCanvas = ui.Canvas(recorder);

    if (fills.isEmpty) {
      for (final Stroke stroke in strokes) {
        renderer.paintStroke(
          recordCanvas,
          stroke,
          layerOpacity: layerOpacity,
        );
      }
    } else {
      // Interleave strokes and fills strictly by timestamp so fills drawn
      // under or over strokes preserve exact visual layering.
      int si = 0;
      int fi = 0;
      while (si < strokes.length || fi < fills.length) {
        final bool takeStroke =
            fi >= fills.length ||
            (si < strokes.length && strokes[si].timestamp <= fills[fi].timestamp);
        if (takeStroke) {
          renderer.paintStroke(
            recordCanvas,
            strokes[si++],
            layerOpacity: layerOpacity,
          );
        } else {
          final FillOperation fill = fills[fi++];
          final CachedFillLayer? cached = fillImageCache?.get(fill.id);
          if (cached != null) {
            final ui.Rect src = ui.Rect.fromLTWH(
              0,
              0,
              cached.image.width.toDouble(),
              cached.image.height.toDouble(),
            );
            final double alpha = (fill.opacity * layerOpacity).clamp(0.0, 1.0);
            recordCanvas.drawImageRect(
              cached.image,
              src,
              cached.sceneRect,
              ui.Paint()
                ..color = ui.Color.fromRGBO(0, 0, 0, alpha)
                ..filterQuality = ui.FilterQuality.medium,
            );
          }
        }
      }
    }

    final ui.Picture picture = recorder.endRecording();
    _cache[layerId] = _CachedLayerPicture(
      signature: signature,
      picture: picture,
    );
    return picture;
  }

  /// Removes and disposes cached pictures for layers no longer in
  /// [activeLayerIds].
  void pruneUnused(Set<String> activeLayerIds) {
    final List<String> staleKeys = _cache.keys
        .where((String id) => !activeLayerIds.contains(id))
        .toList(growable: false);
    for (final String key in staleKeys) {
      _cache.remove(key)?.picture.dispose();
    }
  }

  /// Disposes all cached native [ui.Picture] handles.
  void dispose() {
    for (final _CachedLayerPicture entry in _cache.values) {
      entry.picture.dispose();
    }
    _cache.clear();
  }

  int _computeSignature({
    required List<Stroke> strokes,
    required List<FillOperation> fills,
    required FillImageCache? fillImageCache,
    required double layerOpacity,
  }) {
    final int quantizedOpacity = (layerOpacity.clamp(0.0, 1.0) * 1000).round();
    return Object.hash(
      quantizedOpacity,
      Object.hashAll(
        strokes.map<int>(
          (Stroke s) => Object.hash(
            s.id,
            s.points.length,
            s.points.isNotEmpty ? s.points.first.x : 0.0,
            s.points.isNotEmpty ? s.points.first.y : 0.0,
            s.points.isNotEmpty ? s.points.last.x : 0.0,
            s.points.isNotEmpty ? s.points.last.y : 0.0,
            s.color.toARGB32(),
            s.baseWidth,
            s.brushType,
            s.opacity,
            s.isEraser,
            s.clipToAlpha,
          ),
        ),
      ),
      Object.hashAll(
        fills.map<int>((FillOperation f) {
          final CachedFillLayer? cached = fillImageCache?.get(f.id);
          return Object.hash(
            f.id,
            f.color.toARGB32(),
            f.opacity,
            cached?.image.width,
            cached?.image.height,
          );
        }),
      ),
    );
  }
}
