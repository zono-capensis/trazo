import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io' show Directory, File;

import 'package:path_provider/path_provider.dart'
    show getApplicationDocumentsDirectory;

import '../models/canvas_document.dart';

/// Storage abstraction decoupling UI and canvas state from the local filesystem
/// (easily testable with mocks or temporary directories).
abstract class CanvasRepository {
  /// Lists lightweight metadata summaries sorted by most recently updated.
  Future<List<CanvasDocumentSummary>> listDocuments();

  /// Loads a full [CanvasDocument] (including all layers and strokes) by [id].
  Future<CanvasDocument?> loadDocument(String id);

  /// Persists [document] and updates the lightweight project index.
  Future<CanvasDocumentSummary> saveDocument(CanvasDocument document);

  /// Renames the document identified by [id] to [newTitle].
  Future<CanvasDocumentSummary?> renameDocument(String id, String newTitle);

  /// Deletes the document identified by [id] from storage and the index.
  Future<bool> deleteDocument(String id);
}

/// Callback supplying the root directory used by [FileCanvasRepository].
typedef StorageDirectoryProvider = Future<Directory> Function();

/// Local JSON file implementation of [CanvasRepository].
///
/// Layout inside the storage root:
/// - `index.json`: lightweight metadata list (`id`, `title`, `updatedAt`,
///   `strokeCount`) for instant gallery listing without deserializing strokes.
/// - `docs/<id>.json`: full serialized [CanvasDocument].
class FileCanvasRepository implements CanvasRepository {
  /// Creates a [FileCanvasRepository].
  ///
  /// When [directoryProvider] is omitted, stores files under
  /// `<ApplicationDocumentsDirectory>/trazo_projects`.
  FileCanvasRepository({StorageDirectoryProvider? directoryProvider})
    : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider;

  static final RegExp _safeIdPattern = RegExp(r'^[a-zA-Z0-9_-]+$');

  final StorageDirectoryProvider _directoryProvider;
  Future<void> _ioChain = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final Future<T> next = _ioChain.then((_) => action());
    _ioChain = next.then((_) {}, onError: (_) {});
    return next;
  }

  static Future<Directory> _defaultDirectoryProvider() async {
    final Directory appDocs = await getApplicationDocumentsDirectory();
    return Directory('${appDocs.path}/trazo_projects');
  }

  Future<Directory> _ensureRootDir() async {
    final Directory dir = await _directoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _ensureDocsDir() async {
    final Directory root = await _ensureRootDir();
    final Directory docsDir = Directory('${root.path}/docs');
    if (!await docsDir.exists()) {
      await docsDir.create(recursive: true);
    }
    return docsDir;
  }

  Future<File> _indexFile() async {
    final Directory root = await _ensureRootDir();
    return File('${root.path}/index.json');
  }

  Future<File> _documentFile(String id) async {
    if (!_safeIdPattern.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Invalid document identifier');
    }
    final Directory docsDir = await _ensureDocsDir();
    return File('${docsDir.path}/$id.json');
  }

  Future<void> _atomicWriteString(File target, String contents) async {
    final File tempFile = File('${target.path}.tmp');
    await tempFile.writeAsString(contents, flush: true);
    await tempFile.rename(target.path);
  }

  Future<List<CanvasDocumentSummary>> _readIndex() async {
    final File indexFile = await _indexFile();
    if (!await indexFile.exists()) {
      return <CanvasDocumentSummary>[];
    }
    try {
      final String raw = await indexFile.readAsString();
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return <CanvasDocumentSummary>[];
      }
      final Object? rawList = decoded['documents'];
      if (rawList is! List) {
        return <CanvasDocumentSummary>[];
      }
      final List<CanvasDocumentSummary> summaries = rawList
          .map<CanvasDocumentSummary>(
            (dynamic item) => CanvasDocumentSummary.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList();
      summaries.sort(
        (CanvasDocumentSummary a, CanvasDocumentSummary b) =>
            b.updatedAt.compareTo(a.updatedAt),
      );
      return summaries;
    } catch (_) {
      return <CanvasDocumentSummary>[];
    }
  }

  Future<void> _writeIndex(List<CanvasDocumentSummary> summaries) async {
    final List<CanvasDocumentSummary> sorted =
        List<CanvasDocumentSummary>.from(summaries)..sort(
          (CanvasDocumentSummary a, CanvasDocumentSummary b) =>
              b.updatedAt.compareTo(a.updatedAt),
        );
    final File indexFile = await _indexFile();
    final String payload = jsonEncode(<String, dynamic>{
      'version': 1,
      'documents': sorted
          .map<Map<String, dynamic>>((CanvasDocumentSummary s) => s.toJson())
          .toList(growable: false),
    });
    await _atomicWriteString(indexFile, payload);
  }

  @override
  Future<List<CanvasDocumentSummary>> listDocuments() async {
    final List<CanvasDocumentSummary> entries = await _readIndex();
    return List<CanvasDocumentSummary>.unmodifiable(entries);
  }

  @override
  Future<CanvasDocument?> loadDocument(String id) async {
    if (!_safeIdPattern.hasMatch(id)) {
      return null;
    }
    final File docFile = await _documentFile(id);
    if (!await docFile.exists()) {
      return null;
    }
    try {
      final String raw = await docFile.readAsString();
      return CanvasDocument.fromJsonString(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CanvasDocumentSummary> saveDocument(CanvasDocument document) {
    return _serialized<CanvasDocumentSummary>(() async {
      final File docFile = await _documentFile(document.id);
      await _atomicWriteString(docFile, document.toJsonString());

      final CanvasDocumentSummary summary = document.toSummary();
      final List<CanvasDocumentSummary> index = await _readIndex();
      final int existingIndex = index.indexWhere(
        (CanvasDocumentSummary entry) => entry.id == document.id,
      );
      if (existingIndex >= 0) {
        index[existingIndex] = summary;
      } else {
        index.add(summary);
      }
      await _writeIndex(index);
      return summary;
    });
  }

  @override
  Future<CanvasDocumentSummary?> renameDocument(
    String id,
    String newTitle,
  ) async {
    final String trimmed = newTitle.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final CanvasDocument? existing = await loadDocument(id);
    if (existing == null) {
      return null;
    }
    final CanvasDocument updated = existing.copyWith(
      title: trimmed,
      updatedAt: DateTime.now().toUtc(),
    );
    return saveDocument(updated);
  }

  @override
  Future<bool> deleteDocument(String id) async {
    if (!_safeIdPattern.hasMatch(id)) {
      return false;
    }
    final File docFile = await _documentFile(id);
    bool removedAny = false;
    if (await docFile.exists()) {
      await docFile.delete();
      removedAny = true;
    }

    final List<CanvasDocumentSummary> index = await _readIndex();
    final int beforeLen = index.length;
    index.removeWhere((CanvasDocumentSummary entry) => entry.id == id);
    if (index.length != beforeLen) {
      await _writeIndex(index);
      removedAny = true;
    }
    return removedAny;
  }
}

/// Fast in-memory [CanvasRepository] implementation for unit and widget tests.
class InMemoryCanvasRepository implements CanvasRepository {
  /// Creates an [InMemoryCanvasRepository] optionally seeded with [initial].
  InMemoryCanvasRepository({List<CanvasDocument>? initial}) {
    if (initial != null) {
      for (final CanvasDocument doc in initial) {
        _documents[doc.id] = doc;
      }
    }
  }

  final Map<String, CanvasDocument> _documents = <String, CanvasDocument>{};

  @override
  Future<List<CanvasDocumentSummary>> listDocuments() async {
    final List<CanvasDocumentSummary> summaries = _documents.values
        .map<CanvasDocumentSummary>((CanvasDocument doc) => doc.toSummary())
        .toList();
    summaries.sort(
      (CanvasDocumentSummary a, CanvasDocumentSummary b) =>
          b.updatedAt.compareTo(a.updatedAt),
    );
    return List<CanvasDocumentSummary>.unmodifiable(summaries);
  }

  @override
  Future<CanvasDocument?> loadDocument(String id) async {
    return _documents[id];
  }

  @override
  Future<CanvasDocumentSummary> saveDocument(CanvasDocument document) async {
    _documents[document.id] = document;
    return document.toSummary();
  }

  @override
  Future<CanvasDocumentSummary?> renameDocument(
    String id,
    String newTitle,
  ) async {
    final String trimmed = newTitle.trim();
    final CanvasDocument? existing = _documents[id];
    if (trimmed.isEmpty || existing == null) {
      return null;
    }
    final CanvasDocument updated = existing.copyWith(
      title: trimmed,
      updatedAt: DateTime.now().toUtc(),
    );
    _documents[id] = updated;
    return updated.toSummary();
  }

  @override
  Future<bool> deleteDocument(String id) async {
    return _documents.remove(id) != null;
  }
}
