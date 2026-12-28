import 'dart:collection' show UnmodifiableListView;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/color_palette.dart';
import '../storage/color_palette_repository.dart';

/// Manages user-saved [ColorPalette]s globally across all Trazo projects with
/// persistent local JSON storage.
class ColorPaletteController extends ChangeNotifier {
  /// Creates a [ColorPaletteController].
  ColorPaletteController({ColorPaletteRepository? repository})
    : _repository = repository ?? FileColorPaletteRepository();

  final ColorPaletteRepository _repository;
  final List<ColorPalette> _palettes = <ColorPalette>[];
  bool _loaded = false;
  bool _disposed = false;

  /// Read-only list of saved color palettes.
  List<ColorPalette> get palettes =>
      UnmodifiableListView<ColorPalette>(_palettes);

  /// Whether palettes have finished initial load from storage.
  bool get isLoaded => _loaded;

  /// Loads persisted palettes from [ColorPaletteRepository].
  Future<void> load() async {
    if (_loaded || _disposed) {
      return;
    }
    try {
      final List<ColorPalette> persisted = await _repository.loadPalettes();
      if (_disposed) {
        return;
      }
      _loaded = true;
      if (persisted.isNotEmpty) {
        final Set<String> existingIds = _palettes
            .map<String>((ColorPalette p) => p.id)
            .toSet();
        for (final ColorPalette p in persisted) {
          if (!existingIds.contains(p.id)) {
            _palettes.add(p);
          }
        }
      }
      _notifySafe();
    } catch (_) {
      _loaded = true;
    }
  }

  /// Creates a new named palette (optionally seeded with [initialColors]).
  Future<ColorPalette?> createPalette(
    String name, {
    List<Color> initialColors = const <Color>[],
  }) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final ColorPalette created = ColorPalette(
      id: ColorPalette.generateId(),
      name: trimmed,
      colors: initialColors
          .map<int>((Color c) => c.toARGB32() | 0xFF000000)
          .toList(growable: false),
    );
    _palettes.add(created);
    _notifySafe();
    await _persist();
    return created;
  }

  /// Saves [color] into the palette identified by [paletteId] (deduplicated).
  Future<bool> addColorToPalette(String paletteId, Color color) async {
    final int index = _palettes.indexWhere((ColorPalette p) => p.id == paletteId);
    if (index < 0) {
      return false;
    }
    final int argb = color.toARGB32() | 0xFF000000;
    final ColorPalette current = _palettes[index];
    if (current.colors.contains(argb)) {
      return false;
    }
    _palettes[index] = current.copyWith(colors: <int>[...current.colors, argb]);
    _notifySafe();
    await _persist();
    return true;
  }

  /// Removes [color] from the palette identified by [paletteId].
  Future<bool> removeColorFromPalette(String paletteId, Color color) async {
    final int index = _palettes.indexWhere((ColorPalette p) => p.id == paletteId);
    if (index < 0) {
      return false;
    }
    final int argb = color.toARGB32() | 0xFF000000;
    final ColorPalette current = _palettes[index];
    if (!current.colors.contains(argb)) {
      return false;
    }
    _palettes[index] = current.copyWith(
      colors: current.colors.where((int c) => c != argb).toList(growable: false),
    );
    _notifySafe();
    await _persist();
    return true;
  }

  /// Deletes the palette identified by [paletteId].
  Future<bool> deletePalette(String paletteId) async {
    final int before = _palettes.length;
    _palettes.removeWhere((ColorPalette p) => p.id == paletteId);
    if (_palettes.length == before) {
      return false;
    }
    _notifySafe();
    await _persist();
    return true;
  }

  Future<void> _persist() async {
    try {
      await _repository.savePalettes(_palettes);
    } catch (_) {
      // Never crash the color picker if storage is unavailable.
    }
  }

  void _notifySafe() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
