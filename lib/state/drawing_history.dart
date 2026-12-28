import 'dart:collection' show UnmodifiableListView, UnmodifiableSetView;

import 'package:flutter/foundation.dart' show ChangeNotifier, immutable;

import '../models/fill_operation.dart';
import '../models/stroke.dart';
import '../models/stroke_batch_operation.dart';

/// Descriptor returned by [DrawingHistory.undoOperation] and
/// [DrawingHistory.redoOperation] so callers can broadcast stroke, fill, or
/// selection-batch undo/redo events seamlessly.
@immutable
class HistoryOperationOutcome {
  /// Creates a [HistoryOperationOutcome].
  const HistoryOperationOutcome({
    required this.id,
    required this.authorId,
    required this.isFill,
    this.isBatch = false,
    this.stroke,
    this.fill,
    this.batch,
  });

  /// Operation identifier (`stroke.id`, `fill.id`, or `batch.id`).
  final String id;

  /// Author owning this operation.
  final String authorId;

  /// Whether this entry is a [FillOperation].
  final bool isFill;

  /// Whether this entry is a [StrokeBatchOperation] (transform/duplicate/delete).
  final bool isBatch;

  /// Associated [Stroke], when neither fill nor batch.
  final Stroke? stroke;

  /// Associated [FillOperation], when [isFill] is `true`.
  final FillOperation? fill;

  /// Associated [StrokeBatchOperation], when [isBatch] is `true`.
  final StrokeBatchOperation? batch;
}

enum _HistoryEntryKind { stroke, fill, batch }

class _HistoryRef {
  const _HistoryRef({required this.id, required this.kind});

  final String id;
  final _HistoryEntryKind kind;

  bool get isFill => kind == _HistoryEntryKind.fill;
  bool get isBatch => kind == _HistoryEntryKind.batch;
}

/// Manages drawing history with per-`authorId` undo/redo stacks and
/// deterministic ordering for both [Stroke]s and [FillOperation]s.
class DrawingHistory extends ChangeNotifier {
  /// Creates a [DrawingHistory] scoped by default to [defaultAuthorId].
  DrawingHistory({this.defaultAuthorId = 'local-user'});

  /// Author ID used when [undo], [redo], [canUndo], or [canRedo] are invoked
  /// without an explicit author parameter.
  final String defaultAuthorId;

  final List<Stroke> _timeline = <Stroke>[];
  final Set<String> _hiddenStrokeIds = <String>{};

  final List<FillOperation> _fillTimeline = <FillOperation>[];
  final Set<String> _hiddenFillIds = <String>{};

  final Map<String, StrokeBatchOperation> _batchOps =
      <String, StrokeBatchOperation>{};
  final Set<String> _undoneBatchIds = <String>{};

  final Map<String, List<_HistoryRef>> _undoStacks =
      <String, List<_HistoryRef>>{};
  final Map<String, List<_HistoryRef>> _redoStacks =
      <String, List<_HistoryRef>>{};

  List<Stroke>? _cachedVisibleStrokes;
  List<FillOperation>? _cachedVisibleFills;

  /// Read-only list of all currently visible strokes in deterministic order.
  List<Stroke> get strokes {
    final List<Stroke>? cached = _cachedVisibleStrokes;
    if (cached != null) {
      return cached;
    }
    final List<Stroke> visible = _hiddenStrokeIds.isEmpty
        ? List<Stroke>.unmodifiable(_timeline)
        : List<Stroke>.unmodifiable(
            _timeline.where(
              (Stroke stroke) => !_hiddenStrokeIds.contains(stroke.id),
            ),
          );
    _cachedVisibleStrokes = visible;
    return visible;
  }

  /// Read-only list of all currently visible flood fills in deterministic order.
  List<FillOperation> get fills {
    final List<FillOperation>? cached = _cachedVisibleFills;
    if (cached != null) {
      return cached;
    }
    final List<FillOperation> visible = _hiddenFillIds.isEmpty
        ? List<FillOperation>.unmodifiable(_fillTimeline)
        : List<FillOperation>.unmodifiable(
            _fillTimeline.where(
              (FillOperation fill) => !_hiddenFillIds.contains(fill.id),
            ),
          );
    _cachedVisibleFills = visible;
    return visible;
  }

  /// Read-only view of hidden (undone) stroke IDs for `full_state_sync`.
  Set<String> get hiddenStrokeIds =>
      UnmodifiableSetView<String>(_hiddenStrokeIds);

  /// Read-only view of hidden (undone) fill IDs for `full_state_sync`.
  Set<String> get hiddenFillIds => UnmodifiableSetView<String>(_hiddenFillIds);

  /// Whether there is at least one visible stroke or fill on the canvas.
  bool get hasStrokes => strokes.isNotEmpty || fills.isNotEmpty;

  /// Whether [defaultAuthorId] can undo an operation.
  bool get canUndo => canUndoFor(defaultAuthorId);

  /// Whether [defaultAuthorId] can redo a previously undone operation.
  bool get canRedo => canRedoFor(defaultAuthorId);

  /// Whether [authorId] has at least one operation available to undo.
  bool canUndoFor(String authorId) {
    final List<_HistoryRef>? stack = _undoStacks[authorId];
    return stack != null && stack.isNotEmpty;
  }

  /// Whether [authorId] has at least one undone operation available to redo.
  bool canRedoFor(String authorId) {
    final List<_HistoryRef>? stack = _redoStacks[authorId];
    return stack != null && stack.isNotEmpty;
  }

  /// Records a newly committed [stroke] into the deterministically sorted
  /// timeline and updates only that stroke's author's undo/redo stacks.
  void recordStroke(Stroke stroke) {
    final int existingIndex = _timeline.indexWhere(
      (Stroke item) => item.id == stroke.id,
    );
    if (existingIndex >= 0) {
      _timeline[existingIndex] = stroke;
      _timeline.sort(Stroke.compareDeterministic);
      _invalidateAndNotify();
      return;
    }

    _pruneRedoBranch(stroke.authorId);
    _insertStrokeSorted(stroke);
    _undoStacks
        .putIfAbsent(stroke.authorId, () => <_HistoryRef>[])
        .add(_HistoryRef(id: stroke.id, kind: _HistoryEntryKind.stroke));
    _invalidateAndNotify();
  }

  /// Records a newly committed [fill] operation into the timeline and updates
  /// only that fill's author's undo/redo stacks.
  void recordFill(FillOperation fill) {
    final int existingIndex = _fillTimeline.indexWhere(
      (FillOperation item) => item.id == fill.id,
    );
    if (existingIndex >= 0) {
      _fillTimeline[existingIndex] = fill;
      _fillTimeline.sort(FillOperation.compareDeterministic);
      _invalidateAndNotify();
      return;
    }

    _pruneRedoBranch(fill.authorId);
    _insertFillSorted(fill);
    _undoStacks
        .putIfAbsent(fill.authorId, () => <_HistoryRef>[])
        .add(_HistoryRef(id: fill.id, kind: _HistoryEntryKind.fill));
    _invalidateAndNotify();
  }

  /// Applies and records a lasso/transform [StrokeBatchOperation] (`transform`,
  /// `duplicate`, or `delete`) in [op.authorId]'s undo stack so it can be
  /// cleanly undone and redone without affecting other authors.
  void recordStrokeBatch(StrokeBatchOperation op) {
    if (_batchOps.containsKey(op.id)) {
      return;
    }
    _pruneRedoBranch(op.authorId);
    _batchOps[op.id] = op;
    _undoneBatchIds.remove(op.id);
    _applyBatchForward(op);
    _undoStacks
        .putIfAbsent(op.authorId, () => <_HistoryRef>[])
        .add(_HistoryRef(id: op.id, kind: _HistoryEntryKind.batch));
    _invalidateAndNotify();
  }

  /// Undoes the most recent operation belonging to [authorId], returning the
  /// undone [Stroke] if it was a stroke (or `null` if it was a fill or empty).
  Stroke? undo({String? authorId}) {
    return undoOperation(authorId: authorId)?.stroke;
  }

  /// Redoes the most recently undone operation belonging to [authorId],
  /// returning the restored [Stroke] if it was a stroke.
  Stroke? redo({String? authorId}) {
    return redoOperation(authorId: authorId)?.stroke;
  }

  /// Undoes the most recent stroke or fill belonging to [authorId].
  HistoryOperationOutcome? undoOperation({String? authorId}) {
    final String targetAuthor = authorId ?? defaultAuthorId;
    final List<_HistoryRef>? undoStack = _undoStacks[targetAuthor];
    if (undoStack == null || undoStack.isEmpty) {
      return null;
    }

    final _HistoryRef ref = undoStack.removeLast();
    StrokeBatchOperation? batchOp;
    switch (ref.kind) {
      case _HistoryEntryKind.fill:
        _hiddenFillIds.add(ref.id);
      case _HistoryEntryKind.stroke:
        _hiddenStrokeIds.add(ref.id);
      case _HistoryEntryKind.batch:
        batchOp = _batchOps[ref.id];
        if (batchOp != null) {
          _undoneBatchIds.add(ref.id);
          _applyBatchBackward(batchOp);
        }
    }
    _redoStacks.putIfAbsent(targetAuthor, () => <_HistoryRef>[]).add(ref);
    _invalidateAndNotify();

    return HistoryOperationOutcome(
      id: ref.id,
      authorId: targetAuthor,
      isFill: ref.isFill,
      isBatch: ref.isBatch,
      stroke: ref.kind == _HistoryEntryKind.stroke
          ? _findStrokeById(ref.id)
          : null,
      fill: ref.isFill ? _findFillById(ref.id) : null,
      batch: batchOp,
    );
  }

  /// Redoes the most recently undone stroke, fill, or batch belonging to [authorId].
  HistoryOperationOutcome? redoOperation({String? authorId}) {
    final String targetAuthor = authorId ?? defaultAuthorId;
    final List<_HistoryRef>? redoStack = _redoStacks[targetAuthor];
    if (redoStack == null || redoStack.isEmpty) {
      return null;
    }

    final _HistoryRef ref = redoStack.removeLast();
    StrokeBatchOperation? batchOp;
    switch (ref.kind) {
      case _HistoryEntryKind.fill:
        _hiddenFillIds.remove(ref.id);
      case _HistoryEntryKind.stroke:
        _hiddenStrokeIds.remove(ref.id);
      case _HistoryEntryKind.batch:
        batchOp = _batchOps[ref.id];
        if (batchOp != null) {
          _undoneBatchIds.remove(ref.id);
          _applyBatchForward(batchOp);
        }
    }
    _undoStacks.putIfAbsent(targetAuthor, () => <_HistoryRef>[]).add(ref);
    _invalidateAndNotify();

    return HistoryOperationOutcome(
      id: ref.id,
      authorId: targetAuthor,
      isFill: ref.isFill,
      isBatch: ref.isBatch,
      stroke: ref.kind == _HistoryEntryKind.stroke
          ? _findStrokeById(ref.id)
          : null,
      fill: ref.isFill ? _findFillById(ref.id) : null,
      batch: batchOp,
    );
  }

  /// Applies a remote `undo` event for [authorId], targeting [strokeId] (which
  /// may identify either a stroke or a fill operation).
  Stroke? applyRemoteUndo({required String authorId, String? strokeId}) {
    if (strokeId == null) {
      return undo(authorId: authorId);
    }

    final Stroke? targetStroke = _findStrokeById(strokeId);
    if (targetStroke != null && targetStroke.authorId == authorId) {
      if (_hiddenStrokeIds.contains(strokeId)) {
        return targetStroke;
      }
      _undoStacks[authorId]?.removeWhere(
        (_HistoryRef r) =>
            r.kind == _HistoryEntryKind.stroke && r.id == strokeId,
      );
      _hiddenStrokeIds.add(strokeId);
      final List<_HistoryRef> redoStack = _redoStacks.putIfAbsent(
        authorId,
        () => <_HistoryRef>[],
      );
      if (!redoStack.any(
        (_HistoryRef r) =>
            r.kind == _HistoryEntryKind.stroke && r.id == strokeId,
      )) {
        redoStack.add(_HistoryRef(id: strokeId, kind: _HistoryEntryKind.stroke));
      }
      _invalidateAndNotify();
      return targetStroke;
    }

    final FillOperation? targetFill = _findFillById(strokeId);
    if (targetFill != null && targetFill.authorId == authorId) {
      if (_hiddenFillIds.contains(strokeId)) {
        return null;
      }
      _undoStacks[authorId]?.removeWhere(
        (_HistoryRef r) => r.isFill && r.id == strokeId,
      );
      _hiddenFillIds.add(strokeId);
      final List<_HistoryRef> redoStack = _redoStacks.putIfAbsent(
        authorId,
        () => <_HistoryRef>[],
      );
      if (!redoStack.any((_HistoryRef r) => r.isFill && r.id == strokeId)) {
        redoStack.add(_HistoryRef(id: strokeId, kind: _HistoryEntryKind.fill));
      }
      _invalidateAndNotify();
      return null;
    }

    final StrokeBatchOperation? targetBatch = _batchOps[strokeId];
    if (targetBatch != null && targetBatch.authorId == authorId) {
      if (_undoneBatchIds.contains(strokeId)) {
        return null;
      }
      _undoStacks[authorId]?.removeWhere(
        (_HistoryRef r) => r.isBatch && r.id == strokeId,
      );
      _undoneBatchIds.add(strokeId);
      _applyBatchBackward(targetBatch);
      final List<_HistoryRef> redoStack = _redoStacks.putIfAbsent(
        authorId,
        () => <_HistoryRef>[],
      );
      if (!redoStack.any((_HistoryRef r) => r.isBatch && r.id == strokeId)) {
        redoStack.add(_HistoryRef(id: strokeId, kind: _HistoryEntryKind.batch));
      }
      _invalidateAndNotify();
    }
    return null;
  }

  /// Applies a remote `redo` event for [authorId], targeting [strokeId].
  Stroke? applyRemoteRedo({required String authorId, String? strokeId}) {
    if (strokeId == null) {
      return redo(authorId: authorId);
    }

    final Stroke? targetStroke = _findStrokeById(strokeId);
    if (targetStroke != null && targetStroke.authorId == authorId) {
      if (!_hiddenStrokeIds.contains(strokeId)) {
        return targetStroke;
      }
      _redoStacks[authorId]?.removeWhere(
        (_HistoryRef r) =>
            r.kind == _HistoryEntryKind.stroke && r.id == strokeId,
      );
      _hiddenStrokeIds.remove(strokeId);
      final List<_HistoryRef> undoStack = _undoStacks.putIfAbsent(
        authorId,
        () => <_HistoryRef>[],
      );
      if (!undoStack.any(
        (_HistoryRef r) =>
            r.kind == _HistoryEntryKind.stroke && r.id == strokeId,
      )) {
        undoStack.add(_HistoryRef(id: strokeId, kind: _HistoryEntryKind.stroke));
      }
      _invalidateAndNotify();
      return targetStroke;
    }

    final FillOperation? targetFill = _findFillById(strokeId);
    if (targetFill != null && targetFill.authorId == authorId) {
      if (!_hiddenFillIds.contains(strokeId)) {
        return null;
      }
      _redoStacks[authorId]?.removeWhere(
        (_HistoryRef r) => r.isFill && r.id == strokeId,
      );
      _hiddenFillIds.remove(strokeId);
      final List<_HistoryRef> undoStack = _undoStacks.putIfAbsent(
        authorId,
        () => <_HistoryRef>[],
      );
      if (!undoStack.any((_HistoryRef r) => r.isFill && r.id == strokeId)) {
        undoStack.add(_HistoryRef(id: strokeId, kind: _HistoryEntryKind.fill));
      }
      _invalidateAndNotify();
      return null;
    }

    final StrokeBatchOperation? targetBatch = _batchOps[strokeId];
    if (targetBatch != null && targetBatch.authorId == authorId) {
      if (!_undoneBatchIds.contains(strokeId)) {
        return null;
      }
      _redoStacks[authorId]?.removeWhere(
        (_HistoryRef r) => r.isBatch && r.id == strokeId,
      );
      _undoneBatchIds.remove(strokeId);
      _applyBatchForward(targetBatch);
      final List<_HistoryRef> undoStack = _undoStacks.putIfAbsent(
        authorId,
        () => <_HistoryRef>[],
      );
      if (!undoStack.any((_HistoryRef r) => r.isBatch && r.id == strokeId)) {
        undoStack.add(_HistoryRef(id: strokeId, kind: _HistoryEntryKind.batch));
      }
      _invalidateAndNotify();
    }
    return null;
  }

  /// Deterministically merges a `full_state_sync` snapshot from a remote peer
  /// without discarding concurrent local strokes or fills.
  void applyFullState({
    required List<Stroke> strokes,
    required Set<String> hiddenStrokeIds,
    List<FillOperation> fills = const <FillOperation>[],
    Set<String> hiddenFillIds = const <String>{},
  }) {
    final Map<String, Stroke> mergedStrokes = <String, Stroke>{
      for (final Stroke local in _timeline) local.id: local,
    };
    for (final Stroke remote in strokes) {
      mergedStrokes[remote.id] = remote;
    }
    _timeline
      ..clear()
      ..addAll(mergedStrokes.values)
      ..sort(Stroke.compareDeterministic);

    _hiddenStrokeIds
      ..addAll(hiddenStrokeIds)
      ..removeWhere((String id) => !mergedStrokes.containsKey(id));

    final Map<String, FillOperation> mergedFills = <String, FillOperation>{
      for (final FillOperation local in _fillTimeline) local.id: local,
    };
    for (final FillOperation remote in fills) {
      mergedFills[remote.id] = remote;
    }
    _fillTimeline
      ..clear()
      ..addAll(mergedFills.values)
      ..sort(FillOperation.compareDeterministic);

    _hiddenFillIds
      ..addAll(hiddenFillIds)
      ..removeWhere((String id) => !mergedFills.containsKey(id));

    _rebuildAuthorStacks();
    _invalidateAndNotify();
  }

  /// Duplicates all currently visible strokes on [sourceLayerId] onto
  /// [targetLayerId] with fresh UUIDs (without mutating the originals) and
  /// records them as a single Undo/Redo-able batch operation for [authorId].
  ///
  /// Returns the created [StrokeBatchOperation], or `null` if [sourceLayerId]
  /// has no visible strokes.
  StrokeBatchOperation? duplicateStrokesForLayer({
    required String sourceLayerId,
    required String targetLayerId,
    String? authorId,
  }) {
    final List<Stroke> sourceStrokes = strokes
        .where((Stroke s) => s.layerId == sourceLayerId)
        .toList(growable: false);
    if (sourceStrokes.isEmpty) {
      return null;
    }

    final String effectiveAuthor = authorId ?? defaultAuthorId;
    final int baseTs = DateTime.now().microsecondsSinceEpoch;
    final List<Stroke> copiedStrokes = List<Stroke>.generate(
      sourceStrokes.length,
      (int i) => sourceStrokes[i].copyWith(
        id: Stroke.generateId(),
        layerId: targetLayerId,
        timestamp: baseTs + i,
      ),
      growable: false,
    );

    final StrokeBatchOperation batch = StrokeBatchOperation(
      id: StrokeBatchOperation.generateId(),
      authorId: effectiveAuthor,
      kind: StrokeBatchKind.duplicate,
      afterStrokes: copiedStrokes,
      timestamp: baseTs,
    );
    recordStrokeBatch(batch);
    return batch;
  }

  /// Removes all strokes and fills belonging to [layerId].
  void removeStrokesForLayer(String layerId) {
    final Set<String> removedStrokeIds = <String>{
      for (final Stroke stroke in _timeline)
        if (stroke.layerId == layerId) stroke.id,
    };
    final Set<String> removedFillIds = <String>{
      for (final FillOperation fill in _fillTimeline)
        if (fill.layerId == layerId) fill.id,
    };
    if (removedStrokeIds.isEmpty && removedFillIds.isEmpty) {
      return;
    }

    _timeline.removeWhere((Stroke s) => removedStrokeIds.contains(s.id));
    _hiddenStrokeIds.removeAll(removedStrokeIds);

    _fillTimeline.removeWhere((FillOperation f) => removedFillIds.contains(f.id));
    _hiddenFillIds.removeAll(removedFillIds);

    for (final List<_HistoryRef> stack in _undoStacks.values) {
      stack.removeWhere(
        (_HistoryRef r) =>
            (r.isFill && removedFillIds.contains(r.id)) ||
            (!r.isFill && removedStrokeIds.contains(r.id)),
      );
    }
    for (final List<_HistoryRef> stack in _redoStacks.values) {
      stack.removeWhere(
        (_HistoryRef r) =>
            (r.isFill && removedFillIds.contains(r.id)) ||
            (!r.isFill && removedStrokeIds.contains(r.id)),
      );
    }
    _invalidateAndNotify();
  }

  /// Replaces the entire timeline with [strokes] and optional [fills] (used
  /// when opening a saved `CanvasDocument`).
  void replaceAllStrokes(
    List<Stroke> strokes, {
    List<FillOperation> fills = const <FillOperation>[],
  }) {
    _timeline
      ..clear()
      ..addAll(strokes)
      ..sort(Stroke.compareDeterministic);
    _hiddenStrokeIds.clear();

    _fillTimeline
      ..clear()
      ..addAll(fills)
      ..sort(FillOperation.compareDeterministic);
    _hiddenFillIds.clear();

    _rebuildAuthorStacks();
    _invalidateAndNotify();
  }

  /// Clears all strokes, fills, and undo/redo stacks for all authors.
  void clear() {
    final bool hadData =
        _timeline.isNotEmpty ||
        _hiddenStrokeIds.isNotEmpty ||
        _fillTimeline.isNotEmpty ||
        _hiddenFillIds.isNotEmpty ||
        _undoStacks.isNotEmpty ||
        _redoStacks.isNotEmpty;
    if (!hadData) {
      return;
    }

    _timeline.clear();
    _hiddenStrokeIds.clear();
    _fillTimeline.clear();
    _hiddenFillIds.clear();
    _batchOps.clear();
    _undoneBatchIds.clear();
    _undoStacks.clear();
    _redoStacks.clear();
    _invalidateAndNotify();
  }

  /// Read-only list of all strokes in timeline (including undone tombstones).
  List<Stroke> get timeline => UnmodifiableListView<Stroke>(_timeline);

  /// Read-only list of all fills in timeline (including undone tombstones).
  List<FillOperation> get fillTimeline =>
      UnmodifiableListView<FillOperation>(_fillTimeline);

  void _applyBatchForward(StrokeBatchOperation op) {
    switch (op.kind) {
      case StrokeBatchKind.transform:
        for (final Stroke after in op.afterStrokes) {
          _upsertStroke(after);
          _hiddenStrokeIds.remove(after.id);
        }
      case StrokeBatchKind.duplicate:
        for (final Stroke copy in op.afterStrokes) {
          _upsertStroke(copy);
          _hiddenStrokeIds.remove(copy.id);
        }
      case StrokeBatchKind.delete:
        for (final Stroke removed in op.beforeStrokes) {
          _hiddenStrokeIds.add(removed.id);
        }
    }
  }

  void _applyBatchBackward(StrokeBatchOperation op) {
    switch (op.kind) {
      case StrokeBatchKind.transform:
        for (final Stroke before in op.beforeStrokes) {
          _upsertStroke(before);
        }
      case StrokeBatchKind.duplicate:
        for (final Stroke copy in op.afterStrokes) {
          _hiddenStrokeIds.add(copy.id);
        }
      case StrokeBatchKind.delete:
        for (final Stroke restored in op.beforeStrokes) {
          _upsertStroke(restored);
          _hiddenStrokeIds.remove(restored.id);
        }
    }
  }

  void _upsertStroke(Stroke stroke) {
    final int idx = _timeline.indexWhere((Stroke s) => s.id == stroke.id);
    if (idx >= 0) {
      _timeline[idx] = stroke;
    } else {
      _insertStrokeSorted(stroke);
    }
  }

  void _pruneRedoBranch(String authorId) {
    final List<_HistoryRef>? redoStack = _redoStacks[authorId];
    if (redoStack == null || redoStack.isEmpty) {
      return;
    }
    final Set<String> prunedStrokes = <String>{
      for (final _HistoryRef ref in redoStack)
        if (ref.kind == _HistoryEntryKind.stroke) ref.id,
    };
    final Set<String> prunedFills = <String>{
      for (final _HistoryRef ref in redoStack)
        if (ref.kind == _HistoryEntryKind.fill) ref.id,
    };
    for (final _HistoryRef ref in redoStack) {
      if (ref.kind == _HistoryEntryKind.batch) {
        final StrokeBatchOperation? op = _batchOps.remove(ref.id);
        _undoneBatchIds.remove(ref.id);
        if (op != null && op.kind == StrokeBatchKind.duplicate) {
          for (final Stroke copy in op.afterStrokes) {
            prunedStrokes.add(copy.id);
          }
        }
      }
    }
    if (prunedStrokes.isNotEmpty) {
      _timeline.removeWhere((Stroke item) => prunedStrokes.contains(item.id));
      _hiddenStrokeIds.removeAll(prunedStrokes);
    }
    if (prunedFills.isNotEmpty) {
      _fillTimeline.removeWhere(
        (FillOperation item) => prunedFills.contains(item.id),
      );
      _hiddenFillIds.removeAll(prunedFills);
    }
    redoStack.clear();
  }

  void _insertStrokeSorted(Stroke stroke) {
    if (_timeline.isEmpty ||
        Stroke.compareDeterministic(_timeline.last, stroke) <= 0) {
      _timeline.add(stroke);
      return;
    }
    int low = 0;
    int high = _timeline.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (Stroke.compareDeterministic(_timeline[mid], stroke) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    _timeline.insert(low, stroke);
  }

  void _insertFillSorted(FillOperation fill) {
    if (_fillTimeline.isEmpty ||
        FillOperation.compareDeterministic(_fillTimeline.last, fill) <= 0) {
      _fillTimeline.add(fill);
      return;
    }
    int low = 0;
    int high = _fillTimeline.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (FillOperation.compareDeterministic(_fillTimeline[mid], fill) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    _fillTimeline.insert(low, fill);
  }

  void _rebuildAuthorStacks() {
    _undoStacks.clear();
    _redoStacks.clear();

    final List<({int timestamp, String authorId, String id, bool isFill, bool hidden})>
    combined =
        <({int timestamp, String authorId, String id, bool isFill, bool hidden})>[
          for (final Stroke s in _timeline)
            (
              timestamp: s.timestamp,
              authorId: s.authorId,
              id: s.id,
              isFill: false,
              hidden: _hiddenStrokeIds.contains(s.id),
            ),
          for (final FillOperation f in _fillTimeline)
            (
              timestamp: f.timestamp,
              authorId: f.authorId,
              id: f.id,
              isFill: true,
              hidden: _hiddenFillIds.contains(f.id),
            ),
        ]..sort((a, b) {
          final int t = a.timestamp.compareTo(b.timestamp);
          if (t != 0) return t;
          final int au = a.authorId.compareTo(b.authorId);
          if (au != 0) return au;
          return a.id.compareTo(b.id);
        });

    for (final entry in combined) {
      final _HistoryRef ref = _HistoryRef(
        id: entry.id,
        kind: entry.isFill
            ? _HistoryEntryKind.fill
            : _HistoryEntryKind.stroke,
      );
      if (entry.hidden) {
        _redoStacks.putIfAbsent(entry.authorId, () => <_HistoryRef>[]).add(ref);
      } else {
        _undoStacks.putIfAbsent(entry.authorId, () => <_HistoryRef>[]).add(ref);
      }
    }
  }

  Stroke? _findStrokeById(String strokeId) {
    for (int i = _timeline.length - 1; i >= 0; i--) {
      final Stroke stroke = _timeline[i];
      if (stroke.id == strokeId) {
        return stroke;
      }
    }
    return null;
  }

  FillOperation? _findFillById(String fillId) {
    for (int i = _fillTimeline.length - 1; i >= 0; i--) {
      final FillOperation fill = _fillTimeline[i];
      if (fill.id == fillId) {
        return fill;
      }
    }
    return null;
  }

  void _invalidateAndNotify() {
    _cachedVisibleStrokes = null;
    _cachedVisibleFills = null;
    notifyListeners();
  }
}
