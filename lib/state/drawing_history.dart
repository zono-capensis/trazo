import 'dart:collection' show UnmodifiableListView, UnmodifiableSetView;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/stroke.dart';

/// Manages drawing history with per-`authorId` undo/redo stacks and
/// deterministic stroke ordering for conflict-free real-time synchronization.
///
/// Strokes are maintained in strict deterministic order
/// ([Stroke.compareDeterministic]: `timestamp`, then `authorId`, then `id`)
/// and hidden via tombstones when undone so that:
/// - One user's `undo()` never removes strokes created by another author.
/// - Calling `redo()` restores the stroke in its exact original Z-order.
/// - Concurrent strokes arriving in different orders on two tablets always
///   converge to the identical stroke list without losing any stroke.
class DrawingHistory extends ChangeNotifier {
  /// Creates a [DrawingHistory] scoped by default to [defaultAuthorId].
  DrawingHistory({this.defaultAuthorId = 'local-user'});

  /// Author ID used when [undo], [redo], [canUndo], or [canRedo] are invoked
  /// without an explicit author parameter.
  final String defaultAuthorId;

  final List<Stroke> _timeline = <Stroke>[];
  final Set<String> _hiddenStrokeIds = <String>{};
  final Map<String, List<String>> _undoStacks = <String, List<String>>{};
  final Map<String, List<String>> _redoStacks = <String, List<String>>{};

  List<Stroke>? _cachedVisibleStrokes;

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

  /// Read-only view of hidden (undone) stroke IDs for `full_state_sync`.
  Set<String> get hiddenStrokeIds => UnmodifiableSetView<String>(_hiddenStrokeIds);

  /// Whether there is at least one visible stroke on the canvas.
  bool get hasStrokes => strokes.isNotEmpty;

  /// Whether [defaultAuthorId] can undo a stroke.
  bool get canUndo => canUndoFor(defaultAuthorId);

  /// Whether [defaultAuthorId] can redo a previously undone stroke.
  bool get canRedo => canRedoFor(defaultAuthorId);

  /// Whether [authorId] has at least one stroke available to undo.
  bool canUndoFor(String authorId) {
    final List<String>? stack = _undoStacks[authorId];
    return stack != null && stack.isNotEmpty;
  }

  /// Whether [authorId] has at least one undone stroke available to redo.
  bool canRedoFor(String authorId) {
    final List<String>? stack = _redoStacks[authorId];
    return stack != null && stack.isNotEmpty;
  }

  /// Records a newly committed [stroke] into the deterministically sorted
  /// timeline and updates only that stroke's author's undo/redo stacks.
  void recordStroke(Stroke stroke) {
    final int existingIndex = _timeline.indexWhere(
      (Stroke item) => item.id == stroke.id,
    );
    if (existingIndex >= 0) {
      // Idempotent update if the stroke was already received.
      _timeline[existingIndex] = stroke;
      _timeline.sort(Stroke.compareDeterministic);
      _invalidateAndNotify();
      return;
    }

    // Discard any previously undone strokes for this author since the new
    // stroke starts a new branch in their personal history.
    final List<String>? redoStack = _redoStacks[stroke.authorId];
    if (redoStack != null && redoStack.isNotEmpty) {
      final Set<String> prunedIds = redoStack.toSet();
      _timeline.removeWhere((Stroke item) => prunedIds.contains(item.id));
      _hiddenStrokeIds.removeAll(prunedIds);
      redoStack.clear();
    }

    _insertSorted(stroke);
    _undoStacks.putIfAbsent(stroke.authorId, () => <String>[]).add(stroke.id);
    _invalidateAndNotify();
  }

  /// Undoes the most recent stroke belonging to [authorId] (defaults to
  /// [defaultAuthorId]).
  ///
  /// Returns the undone [Stroke], or `null` if that author has nothing to undo.
  Stroke? undo({String? authorId}) {
    final String targetAuthor = authorId ?? defaultAuthorId;
    final List<String>? undoStack = _undoStacks[targetAuthor];
    if (undoStack == null || undoStack.isEmpty) {
      return null;
    }

    final String strokeId = undoStack.removeLast();
    _hiddenStrokeIds.add(strokeId);
    _redoStacks.putIfAbsent(targetAuthor, () => <String>[]).add(strokeId);
    _invalidateAndNotify();

    return _findStrokeById(strokeId);
  }

  /// Redoes the most recently undone stroke belonging to [authorId] (defaults
  /// to [defaultAuthorId]), restoring it in its exact deterministic Z-order.
  ///
  /// Returns the restored [Stroke], or `null` if that author has nothing to
  /// redo.
  Stroke? redo({String? authorId}) {
    final String targetAuthor = authorId ?? defaultAuthorId;
    final List<String>? redoStack = _redoStacks[targetAuthor];
    if (redoStack == null || redoStack.isEmpty) {
      return null;
    }

    final String strokeId = redoStack.removeLast();
    _hiddenStrokeIds.remove(strokeId);
    _undoStacks.putIfAbsent(targetAuthor, () => <String>[]).add(strokeId);
    _invalidateAndNotify();

    return _findStrokeById(strokeId);
  }

  /// Applies a remote `undo` event for [authorId], targeting [strokeId] when
  /// provided so out-of-order deliveries remain idempotent.
  Stroke? applyRemoteUndo({required String authorId, String? strokeId}) {
    if (strokeId == null) {
      return undo(authorId: authorId);
    }
    final Stroke? target = _findStrokeById(strokeId);
    if (target == null || target.authorId != authorId) {
      return null;
    }
    if (_hiddenStrokeIds.contains(strokeId)) {
      return target;
    }
    _undoStacks[authorId]?.remove(strokeId);
    _hiddenStrokeIds.add(strokeId);
    final List<String> redoStack = _redoStacks.putIfAbsent(
      authorId,
      () => <String>[],
    );
    if (!redoStack.contains(strokeId)) {
      redoStack.add(strokeId);
    }
    _invalidateAndNotify();
    return target;
  }

  /// Applies a remote `redo` event for [authorId], targeting [strokeId] when
  /// provided so out-of-order deliveries remain idempotent.
  Stroke? applyRemoteRedo({required String authorId, String? strokeId}) {
    if (strokeId == null) {
      return redo(authorId: authorId);
    }
    final Stroke? target = _findStrokeById(strokeId);
    if (target == null || target.authorId != authorId) {
      return null;
    }
    if (!_hiddenStrokeIds.contains(strokeId)) {
      return target;
    }
    _redoStacks[authorId]?.remove(strokeId);
    _hiddenStrokeIds.remove(strokeId);
    final List<String> undoStack = _undoStacks.putIfAbsent(
      authorId,
      () => <String>[],
    );
    if (!undoStack.contains(strokeId)) {
      undoStack.add(strokeId);
    }
    _invalidateAndNotify();
    return target;
  }

  /// Deterministically merges a `full_state_sync` snapshot from a remote peer
  /// without discarding concurrent local strokes.
  void applyFullState({
    required List<Stroke> strokes,
    required Set<String> hiddenStrokeIds,
  }) {
    final Map<String, Stroke> mergedById = <String, Stroke>{
      for (final Stroke local in _timeline) local.id: local,
    };
    for (final Stroke remote in strokes) {
      mergedById[remote.id] = remote;
    }

    _timeline
      ..clear()
      ..addAll(mergedById.values)
      ..sort(Stroke.compareDeterministic);

    _hiddenStrokeIds
      ..addAll(hiddenStrokeIds)
      ..removeWhere((String id) => !mergedById.containsKey(id));

    _rebuildAuthorStacks();
    _invalidateAndNotify();
  }

  /// Removes all strokes belonging to [layerId] from the timeline and from
  /// every author's undo/redo stacks (used when a layer is deleted).
  void removeStrokesForLayer(String layerId) {
    final Set<String> removedIds = <String>{
      for (final Stroke stroke in _timeline)
        if (stroke.layerId == layerId) stroke.id,
    };
    if (removedIds.isEmpty) {
      return;
    }

    _timeline.removeWhere((Stroke stroke) => removedIds.contains(stroke.id));
    _hiddenStrokeIds.removeAll(removedIds);
    for (final List<String> stack in _undoStacks.values) {
      stack.removeWhere(removedIds.contains);
    }
    for (final List<String> stack in _redoStacks.values) {
      stack.removeWhere(removedIds.contains);
    }
    _invalidateAndNotify();
  }

  /// Replaces the entire timeline with [strokes] (used when opening a saved
  /// [CanvasDocument] from local storage), sorting deterministically and
  /// rebuilding per-author undo stacks.
  void replaceAllStrokes(List<Stroke> strokes) {
    _timeline
      ..clear()
      ..addAll(strokes)
      ..sort(Stroke.compareDeterministic);
    _hiddenStrokeIds.clear();
    _rebuildAuthorStacks();
    _invalidateAndNotify();
  }

  /// Clears all strokes and resets undo/redo stacks for all authors.
  void clear() {
    final bool hadData =
        _timeline.isNotEmpty ||
        _hiddenStrokeIds.isNotEmpty ||
        _undoStacks.isNotEmpty ||
        _redoStacks.isNotEmpty;
    if (!hadData) {
      return;
    }

    _timeline.clear();
    _hiddenStrokeIds.clear();
    _undoStacks.clear();
    _redoStacks.clear();
    _invalidateAndNotify();
  }

  /// Read-only list of all strokes currently recorded in the timeline
  /// (including undone tombstones), sorted deterministically.
  List<Stroke> get timeline => UnmodifiableListView<Stroke>(_timeline);

  void _insertSorted(Stroke stroke) {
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

  void _rebuildAuthorStacks() {
    _undoStacks.clear();
    _redoStacks.clear();
    for (final Stroke stroke in _timeline) {
      if (_hiddenStrokeIds.contains(stroke.id)) {
        _redoStacks.putIfAbsent(stroke.authorId, () => <String>[]).add(stroke.id);
      } else {
        _undoStacks.putIfAbsent(stroke.authorId, () => <String>[]).add(stroke.id);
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

  void _invalidateAndNotify() {
    _cachedVisibleStrokes = null;
    notifyListeners();
  }
}
