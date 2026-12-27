import 'dart:collection' show UnmodifiableListView;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/stroke.dart';

/// Manages drawing history with per-`authorId` undo/redo stacks.
///
/// Strokes are stored in a shared timeline and hidden via tombstones when
/// undone so that:
/// - One user's `undo()` never removes strokes created by another author.
/// - Calling `redo()` restores the stroke in its original Z-order relative to
///   other authors' strokes (CRDT-friendly).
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

  /// Read-only list of all currently visible strokes in drawing order.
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

  /// Records a newly committed [stroke] into the timeline and updates only
  /// that stroke's author's undo/redo stacks.
  void recordStroke(Stroke stroke) {
    // Discard any previously undone strokes for this author since the new
    // stroke starts a new branch in their personal history.
    final List<String>? redoStack = _redoStacks[stroke.authorId];
    if (redoStack != null && redoStack.isNotEmpty) {
      final Set<String> prunedIds = redoStack.toSet();
      _timeline.removeWhere((Stroke item) => prunedIds.contains(item.id));
      _hiddenStrokeIds.removeAll(prunedIds);
      redoStack.clear();
    }

    _timeline.add(stroke);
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
  /// to [defaultAuthorId]), restoring it in its original Z-order.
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
  /// (including undone tombstones), primarily useful for diagnostics.
  List<Stroke> get timeline => UnmodifiableListView<Stroke>(_timeline);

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
