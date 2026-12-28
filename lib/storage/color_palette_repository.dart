import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io' show Directory, File;

import 'package:path_provider/path_provider.dart'
    show getApplicationDocumentsDirectory;

import '../models/color_palette.dart';

/// Callback supplying the directory where `color_palettes.json` is stored.
typedef PaletteDirectoryProvider = Future<Directory> Function();

/// Decoupled persistence repository for user-saved [ColorPalette]s.
abstract class ColorPaletteRepository {
  /// Loads all saved palettes in user order.
  Future<List<ColorPalette>> loadPalettes();

  /// Persists the complete ordered list of [palettes].
  Future<void> savePalettes(List<ColorPalette> palettes);
}

/// JSON file-backed [ColorPaletteRepository] saving `color_palettes.json`
/// inside the app's documents directory with serialized atomic writes.
class FileColorPaletteRepository implements ColorPaletteRepository {
  /// Creates a [FileColorPaletteRepository].
  FileColorPaletteRepository({PaletteDirectoryProvider? directoryProvider})
    : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider;

  final PaletteDirectoryProvider _directoryProvider;
  Future<void> _ioChain = Future<void>.value();

  static Future<Directory> _defaultDirectoryProvider() async {
    final Directory appDocs = await getApplicationDocumentsDirectory();
    return Directory('${appDocs.path}/trazo_projects');
  }

  Future<File> _palettesFile() async {
    final Directory dir = await _directoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/color_palettes.json');
  }

  @override
  Future<List<ColorPalette>> loadPalettes() async {
    await _ioChain;
    final File file = await _palettesFile();
    if (!await file.exists()) {
      return <ColorPalette>[];
    }
    try {
      final String raw = await file.readAsString();
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return <ColorPalette>[];
      }
      final Object? rawList = decoded['palettes'];
      if (rawList is! List) {
        return <ColorPalette>[];
      }
      return rawList
          .map<ColorPalette>(
            (dynamic item) =>
                ColorPalette.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
    } catch (_) {
      return <ColorPalette>[];
    }
  }

  @override
  Future<void> savePalettes(List<ColorPalette> palettes) {
    final List<ColorPalette> snapshot = List<ColorPalette>.from(palettes);
    _ioChain = _ioChain.then((_) async {
      final File file = await _palettesFile();
      final String encoded = jsonEncode(<String, dynamic>{
        'version': 1,
        'palettes': snapshot
            .map<Map<String, dynamic>>((ColorPalette p) => p.toJson())
            .toList(growable: false),
      });
      final File temp = File('${file.path}.tmp');
      await temp.writeAsString(encoded, flush: true);
      await temp.rename(file.path);
    });
    return _ioChain;
  }
}

/// In-memory [ColorPaletteRepository] for fast deterministic unit & widget tests.
class InMemoryColorPaletteRepository implements ColorPaletteRepository {
  /// Creates an [InMemoryColorPaletteRepository].
  InMemoryColorPaletteRepository({List<ColorPalette>? initialPalettes})
    : _palettes = List<ColorPalette>.from(
        initialPalettes ?? const <ColorPalette>[],
      );

  List<ColorPalette> _palettes;

  @override
  Future<List<ColorPalette>> loadPalettes() async {
    return List<ColorPalette>.from(_palettes);
  }

  @override
  Future<void> savePalettes(List<ColorPalette> palettes) async {
    _palettes = List<ColorPalette>.from(palettes);
  }
}
