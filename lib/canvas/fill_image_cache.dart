import 'dart:async' show Completer;
import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'flood_fill.dart';

/// Cached GPU-ready [ui.Image] for a single committed [FillOperation] along
/// with its logical scene bounding rectangle.
class CachedFillLayer {
  /// Creates a [CachedFillLayer].
  const CachedFillLayer({
    required this.image,
    required this.sceneRect,
  });

  /// Cropped RGBA image containing the filled pixels.
  final ui.Image image;

  /// Destination rectangle in logical canvas scene coordinates.
  final ui.Rect sceneRect;
}

/// Manages decoded [ui.Image] textures for flood-fill operations, strictly
/// calling `ui.Image.dispose()` when pruned or when the canvas disposes.
class FillImageCache extends ChangeNotifier {
  final Map<String, CachedFillLayer> _entries = <String, CachedFillLayer>{};
  bool _disposed = false;

  /// Returns the cached fill texture for [fillId], if computed.
  CachedFillLayer? get(String fillId) => _entries[fillId];

  /// Decodes [output] into a [ui.Image] and stores it under [fillId],
  /// converting pixel bounds back to scene coordinates via [pixelToSceneScale]
  /// and [sceneOrigin].
  Future<CachedFillLayer?> putFromOutput({
    required String fillId,
    required FloodFillOutput output,
    required double pixelToSceneScale,
    ui.Offset sceneOrigin = ui.Offset.zero,
  }) async {
    if (_disposed || !output.isNotEmpty) {
      return null;
    }

    final ui.Image image = await _decodeRgbaImage(
      output.rgba,
      output.boundsWidth,
      output.boundsHeight,
    );
    if (_disposed) {
      image.dispose();
      return null;
    }

    final ui.Rect sceneRect = ui.Rect.fromLTWH(
      sceneOrigin.dx + (output.boundsX * pixelToSceneScale),
      sceneOrigin.dy + (output.boundsY * pixelToSceneScale),
      output.boundsWidth * pixelToSceneScale,
      output.boundsHeight * pixelToSceneScale,
    );

    final CachedFillLayer? previous = _entries[fillId];
    if (previous != null) {
      previous.image.dispose();
    }
    final CachedFillLayer entry = CachedFillLayer(
      image: image,
      sceneRect: sceneRect,
    );
    _entries[fillId] = entry;
    notifyListeners();
    return entry;
  }

  /// Removes and disposes any cached fill textures whose IDs are not in
  /// [activeFillIds].
  void pruneUnused(Set<String> activeFillIds) {
    final List<String> stale = _entries.keys
        .where((String id) => !activeFillIds.contains(id))
        .toList(growable: false);
    for (final String id in stale) {
      _entries.remove(id)?.image.dispose();
    }
  }

  /// Disposes all cached fill textures.
  @override
  void dispose() {
    _disposed = true;
    for (final CachedFillLayer entry in _entries.values) {
      entry.image.dispose();
    }
    _entries.clear();
    super.dispose();
  }

  static Future<ui.Image> _decodeRgbaImage(
    Uint8List rgba,
    int width,
    int height,
  ) {
    final Completer<ui.Image> completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}
