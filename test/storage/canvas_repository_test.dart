import 'dart:io' show Directory, File;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/storage/storage.dart';

Stroke _sampleStroke(String id) {
  return Stroke(
    id: id,
    authorId: 'user-a',
    layerId: DrawingLayer.defaultLayerId,
    points: const <StrokePoint>[
      StrokePoint(x: 5, y: 10, pressure: 0.5, tilt: 0.0, timestamp: 100),
    ],
    color: const Color(0xFF2563EB),
    baseWidth: 3.5,
    brushType: BrushType.pen,
    timestamp: 100,
  );
}

void main() {
  group('FileCanvasRepository CRUD & lightweight index', () {
    late Directory tempDir;
    late FileCanvasRepository repository;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('trazo_repo_test_');
      repository = FileCanvasRepository(
        directoryProvider: () async => tempDir,
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('saves, lists via lightweight index, loads, renames, and deletes', () async {
      expect(await repository.listDocuments(), isEmpty);

      final CanvasDocument docA = CanvasDocument.createEmpty(
        id: 'doc-a',
        title: 'Primero',
        now: DateTime.utc(2026, 12, 27, 9, 0),
      ).copyWith(strokes: <Stroke>[_sampleStroke('s1')]);

      final CanvasDocument docB = CanvasDocument.createEmpty(
        id: 'doc-b',
        title: 'Segundo',
        now: DateTime.utc(2026, 12, 27, 10, 0),
      ).copyWith(strokes: <Stroke>[_sampleStroke('s2'), _sampleStroke('s3')]);

      await repository.saveDocument(docA);
      await repository.saveDocument(docB);

      // Verify index.json and separate document files exist on disk.
      expect(await File('${tempDir.path}/index.json').exists(), isTrue);
      expect(await File('${tempDir.path}/docs/doc-a.json').exists(), isTrue);
      expect(await File('${tempDir.path}/docs/doc-b.json').exists(), isTrue);

      // Index is sorted newest updatedAt first with accurate stroke counts.
      final List<CanvasDocumentSummary> index = await repository.listDocuments();
      expect(index.map((CanvasDocumentSummary s) => s.id), equals(<String>['doc-b', 'doc-a']));
      expect(index.first.strokeCount, equals(2));
      expect(index.last.strokeCount, equals(1));

      // Load full document round-trip.
      final CanvasDocument? loaded = await repository.loadDocument('doc-b');
      expect(loaded, equals(docB));

      // Rename updates both document JSON and lightweight index.
      final CanvasDocumentSummary? renamed = await repository.renameDocument(
        'doc-a',
        'Renombrado',
      );
      expect(renamed?.title, equals('Renombrado'));
      expect((await repository.loadDocument('doc-a'))?.title, equals('Renombrado'));

      // Delete removes document file and index entry.
      expect(await repository.deleteDocument('doc-b'), isTrue);
      expect(await repository.loadDocument('doc-b'), isNull);
      expect(await File('${tempDir.path}/docs/doc-b.json').exists(), isFalse);
      final List<CanvasDocumentSummary> remaining = await repository
          .listDocuments();
      expect(remaining.map((CanvasDocumentSummary s) => s.id), equals(<String>['doc-a']));
    });
  });

  group('AutoSaveController debounce', () {
    test('coalesces rapid scheduleSave calls into a single repository write', () async {
      int saveCount = 0;
      final InMemoryCanvasRepository baseRepo = InMemoryCanvasRepository();
      final _CountingRepository countingRepo = _CountingRepository(
        baseRepo,
        onSave: () => saveCount++,
      );

      final CanvasDocument doc = CanvasDocument.createEmpty(
        id: 'autosave-doc',
        title: 'Autoguardado',
      );
      final AutoSaveController autoSave = AutoSaveController(
        repository: countingRepo,
        snapshotBuilder: () => doc,
        debounceDuration: const Duration(milliseconds: 50),
      );
      addTearDown(autoSave.dispose);

      autoSave.scheduleSave();
      autoSave.scheduleSave();
      autoSave.scheduleSave();
      expect(saveCount, equals(0));
      expect(autoSave.status, equals(AutoSaveStatus.pending));

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(saveCount, equals(1));
      expect(autoSave.status, equals(AutoSaveStatus.saved));

      // flushNow writes immediately without waiting for debounce.
      autoSave.scheduleSave();
      await autoSave.flushNow();
      expect(saveCount, equals(2));
    });
  });
}

class _CountingRepository implements CanvasRepository {
  _CountingRepository(this._inner, {required this.onSave});

  final CanvasRepository _inner;
  final void Function() onSave;

  @override
  Future<bool> deleteDocument(String id) => _inner.deleteDocument(id);

  @override
  Future<List<CanvasDocumentSummary>> listDocuments() => _inner.listDocuments();

  @override
  Future<CanvasDocument?> loadDocument(String id) => _inner.loadDocument(id);

  @override
  Future<CanvasDocumentSummary?> renameDocument(String id, String newTitle) =>
      _inner.renameDocument(id, newTitle);

  @override
  Future<CanvasDocumentSummary> saveDocument(CanvasDocument document) {
    onSave();
    return _inner.saveDocument(document);
  }
}
