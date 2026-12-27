import 'dart:ui' as ui;

import '../models/stroke.dart';
import 'stroke_painter.dart';

class _CachedLayerPicture {
  _CachedLayerPicture({required this.signature, required this.picture});

  final int signature;
  final ui.Picture picture;
}

/// Caches finalized per-layer vector strokes as GPU-ready [ui.Picture] display
/// lists so 120Hz pinch-zoom/pan and unaffected layers never re-run Bézier
/// tessellation or pencil grain loops on every frame.
class CommittedPictureCache {
  final Map<String, _CachedLayerPicture> _cache =
      <String, _CachedLayerPicture>{};

  /// Returns a cached [ui.Picture] for [layerId] containing all [strokes],
  /// recording a new picture only when the layer's stroke list actually changes.
  ui.Picture getOrRecord({
    required String layerId,
    required List<Stroke> strokes,
    required StrokeRenderer renderer,
  }) {
    final int signature = _computeSignature(strokes);
    final _CachedLayerPicture? existing = _cache[layerId];
    if (existing != null && existing.signature == signature) {
      return existing.picture;
    }

    existing?.picture.dispose();

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas recordCanvas = ui.Canvas(recorder);
    for (final Stroke stroke in strokes) {
      renderer.paintStroke(recordCanvas, stroke);
    }
    final ui.Picture picture = recorder.endRecording();
    _cache[layerId] = _CachedLayerPicture(
      signature: signature,
      picture: picture,
    );
    return picture;
  }

  /// Removes cached pictures for any layers no longer present in [activeLayerIds].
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

  int _computeSignature(List<Stroke> strokes) {
    return Object.hashAll(
      strokes.map<int>(
        (Stroke s) => Object.hash(
          s.id,
          s.points.length,
          s.color.toARGB32(),
          s.baseWidth,
          s.brushType,
          s.opacity,
          s.isEraser,
        ),
      ),
    );
  }
}
