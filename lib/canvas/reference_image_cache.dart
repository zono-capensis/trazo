import 'dart:io' show File;
import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Decodes and caches local reference images as GPU-ready [ui.Image] instances
/// keyed by filesystem path, notifying painters once decoding completes.
class ReferenceImageCache extends ChangeNotifier {
  final Map<String, ui.Image> _images = <String, ui.Image>{};
  final Set<String> _loadingPaths = <String>{};
  bool _disposed = false;

  /// Returns the decoded [ui.Image] for [path], or `null` if not loaded yet.
  ///
  /// Automatically kicks off an asynchronous load if [path] is not cached.
  ui.Image? getImage(String path) {
    final ui.Image? cached = _images[path];
    if (cached != null) {
      return cached;
    }
    if (!_loadingPaths.contains(path) && !_disposed) {
      _loadFromFile(path);
    }
    return null;
  }

  /// Inserts a pre-decoded [image] directly (useful for testing).
  void putImage(String path, ui.Image image) {
    if (_disposed) {
      image.dispose();
      return;
    }
    final ui.Image? previous = _images[path];
    if (previous != null && !identical(previous, image)) {
      previous.dispose();
    }
    _images[path] = image;
    notifyListeners();
  }

  /// Preloads and decodes an image from [path].
  Future<ui.Image?> preload(String path) async {
    final ui.Image? cached = _images[path];
    if (cached != null) {
      return cached;
    }
    return _loadFromFile(path);
  }

  Future<ui.Image?> _loadFromFile(String path) async {
    if (_loadingPaths.contains(path) || _disposed) {
      return null;
    }
    _loadingPaths.add(path);
    try {
      final File file = File(path);
      if (!await file.exists()) {
        return null;
      }
      final Uint8List bytes = await file.readAsBytes();
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      codec.dispose();

      if (_disposed) {
        frame.image.dispose();
        return null;
      }

      final ui.Image? previous = _images[path];
      if (previous != null && !identical(previous, frame.image)) {
        previous.dispose();
      }
      _images[path] = frame.image;
      notifyListeners();
      return frame.image;
    } catch (_) {
      return null;
    } finally {
      _loadingPaths.remove(path);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final ui.Image image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _loadingPaths.clear();
    super.dispose();
  }
}
