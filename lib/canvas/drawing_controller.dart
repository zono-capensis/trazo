import 'dart:collection' show UnmodifiableListView;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;

import '../models/brush_type.dart';
import '../models/drawing_layer.dart';
import '../models/fill_operation.dart';
import '../models/stroke.dart';
import '../models/stroke_batch_operation.dart';
import '../models/stroke_point.dart';
import '../state/drawing_history.dart';

/// Internal mutable stroke data kept while a stroke is actively being drawn,
/// avoiding O(N^2) list copies on 120Hz+ stylus move events.
class ActiveStrokeState {
  ActiveStrokeState({
    required this.id,
    required this.authorId,
    required this.layerId,
    required this.color,
    required this.baseWidth,
    required this.brushType,
    required this.isEraser,
    required this.opacity,
    this.clipToAlpha = false,
    required this.timestamp,
    required StrokePoint initialPoint,
  }) : _points = <StrokePoint>[initialPoint];

  final String id;
  final String authorId;
  final String layerId;
  final Color color;
  final double baseWidth;
  final BrushType brushType;
  final bool isEraser;
  final double opacity;
  final bool clipToAlpha;
  final int timestamp;
  final List<StrokePoint> _points;

  /// Read-only view of points currently collected in this active stroke.
  List<StrokePoint> get points => UnmodifiableListView<StrokePoint>(_points);

  /// Most recently added point in this stroke.
  StrokePoint get lastPoint => _points.last;

  /// Appends a newly sampled point to the active stroke.
  void append(StrokePoint point) {
    _points.add(point);
  }

  /// Replaces all points of this active stroke (e.g. when QuickShape snaps
  /// a hand-drawn stroke into a clean geometric shape).
  void replacePoints(List<StrokePoint> nextPoints) {
    _points
      ..clear()
      ..addAll(nextPoints);
  }

  /// Materializes an immutable [Stroke] suitable for storage and serialization.
  Stroke toImmutableStroke() {
    return Stroke(
      id: id,
      authorId: authorId,
      layerId: layerId,
      points: _points,
      color: color,
      baseWidth: baseWidth,
      brushType: brushType,
      isEraser: isEraser,
      opacity: opacity,
      clipToAlpha: clipToAlpha,
      timestamp: timestamp,
    );
  }
}

class _LayerNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Manages committed (via [DrawingHistory]) and in-progress [Stroke]s with split
/// notification channels so committed and active [RepaintBoundary] layers
/// repaint independently.
class DrawingController {
  /// Creates a [DrawingController].
  ///
  /// If [history] is omitted, an internal [DrawingHistory] is created and
  /// disposed automatically with this controller.
  DrawingController({
    DrawingHistory? history,
    String defaultAuthorId = 'local-user',
  }) : _ownsHistory = history == null,
       _history = history ?? DrawingHistory(defaultAuthorId: defaultAuthorId) {
    _history.addListener(_onHistoryChanged);
  }

  final bool _ownsHistory;
  final DrawingHistory _history;
  final _LayerNotifier _committedNotifier = _LayerNotifier();
  final _LayerNotifier _activeNotifier = _LayerNotifier();

  ActiveStrokeState? _activeState;
  final Map<String, ActiveStrokeState> _remoteActiveStrokes =
      <String, ActiveStrokeState>{};

  /// History controller tracking committed strokes and per-author undo/redo.
  DrawingHistory get history => _history;

  /// Notifies only when committed strokes change (stroke finished, added,
  /// undone, redone, or cleared). Drives the static committed strokes
  /// [RepaintBoundary].
  Listenable get committedListenable => _committedNotifier;

  /// Notifies on every active stroke update (start, point append, end, cancel).
  /// Drives the high-frequency active stroke [RepaintBoundary].
  Listenable get activeStrokeListenable => _activeNotifier;

  /// Read-only view of all visible committed strokes in drawing order.
  List<Stroke> get strokes => _history.strokes;

  /// Read-only view of all visible committed flood-fill operations.
  List<FillOperation> get fills => _history.fills;

  /// Whether the default author can undo a stroke.
  bool get canUndo => _history.canUndo;

  /// Whether the default author can redo a stroke.
  bool get canRedo => _history.canRedo;

  /// Live mutable state of the stroke currently being drawn, if any.
  ActiveStrokeState? get activeStrokeState => _activeState;

  /// Immutable snapshot of the stroke currently being drawn, if any.
  Stroke? get activeStroke => _activeState?.toImmutableStroke();

  /// Whether a local stroke is currently in progress.
  bool get hasActiveStroke => _activeState != null;

  /// Read-only list of live in-progress strokes currently being drawn by
  /// remote participants.
  List<ActiveStrokeState> get remoteActiveStrokes =>
      List<ActiveStrokeState>.unmodifiable(_remoteActiveStrokes.values);

  void _onHistoryChanged() {
    _committedNotifier.notify();
  }

  /// Begins a new active stroke on [layerId].
  void startStroke({
    required String authorId,
    String layerId = DrawingLayer.defaultLayerId,
    required Color color,
    required double baseWidth,
    required StrokePoint initialPoint,
    BrushType brushType = BrushType.pen,
    bool? isEraser,
    double opacity = 1.0,
    bool clipToAlpha = false,
    String? id,
    int? timestamp,
  }) {
    final bool resolvedEraser = isEraser ?? (brushType == BrushType.eraser);
    final BrushType resolvedBrush = resolvedEraser
        ? BrushType.eraser
        : brushType;

    _activeState = ActiveStrokeState(
      id: id ?? Stroke.generateId(),
      authorId: authorId,
      layerId: layerId,
      color: color,
      baseWidth: baseWidth,
      brushType: resolvedBrush,
      isEraser: resolvedEraser,
      opacity: opacity.clamp(0.0, 1.0),
      clipToAlpha: resolvedEraser ? false : clipToAlpha,
      timestamp: timestamp ?? initialPoint.timestamp,
      initialPoint: initialPoint,
    );
    _activeNotifier.notify();
  }

  /// Appends [point] to the currently active stroke.
  void appendPoint(StrokePoint point) {
    final ActiveStrokeState? current = _activeState;
    if (current == null) {
      return;
    }
    current.append(point);
    _activeNotifier.notify();
  }

  /// Replaces the points of the currently active stroke (used by QuickShape).
  void replaceActiveStrokePoints(List<StrokePoint> nextPoints) {
    final ActiveStrokeState? current = _activeState;
    if (current == null || nextPoints.isEmpty) {
      return;
    }
    current.replacePoints(nextPoints);
    _activeNotifier.notify();
  }

  /// Commits the active stroke into [history] and returns the immutable
  /// [Stroke], or `null` if no stroke was active.
  Stroke? endStroke() {
    final ActiveStrokeState? current = _activeState;
    if (current == null) {
      return null;
    }
    final Stroke committed = current.toImmutableStroke();
    _activeState = null;
    _activeNotifier.notify();
    _history.recordStroke(committed);
    return committed;
  }

  /// Discards the currently active stroke without committing it.
  ///
  /// Used when OS palm rejection cancels a pointer or when a two-finger
  /// zoom/pan gesture overrides a tentative touch contact.
  void cancelActiveStroke() {
    if (_activeState == null) {
      return;
    }
    _activeState = null;
    _activeNotifier.notify();
  }

  /// Begins a live remote stroke received from a `stroke_start` sync message.
  void startRemoteStroke(Stroke stroke) {
    if (stroke.points.isEmpty) {
      return;
    }
    final ActiveStrokeState state = ActiveStrokeState(
      id: stroke.id,
      authorId: stroke.authorId,
      layerId: stroke.layerId,
      color: stroke.color,
      baseWidth: stroke.baseWidth,
      brushType: stroke.brushType,
      isEraser: stroke.isEraser,
      opacity: stroke.opacity,
      clipToAlpha: stroke.clipToAlpha,
      timestamp: stroke.timestamp,
      initialPoint: stroke.points.first,
    );
    for (int i = 1; i < stroke.points.length; i++) {
      state.append(stroke.points[i]);
    }
    _remoteActiveStrokes[stroke.id] = state;
    _activeNotifier.notify();
  }

  /// Appends batched points from a `stroke_points_delta` sync message to an
  /// active remote stroke.
  void appendRemotePoints(String strokeId, List<StrokePoint> points) {
    final ActiveStrokeState? remote = _remoteActiveStrokes[strokeId];
    if (remote == null || points.isEmpty) {
      return;
    }
    for (final StrokePoint point in points) {
      remote.append(point);
    }
    _activeNotifier.notify();
  }

  /// Finalizes (or cancels) an active remote stroke on `stroke_end` and
  /// deterministically commits it into [history].
  Stroke? endRemoteStroke(
    String strokeId, {
    Stroke? finalStroke,
    bool cancelled = false,
  }) {
    final ActiveStrokeState? remote = _remoteActiveStrokes.remove(strokeId);
    if (remote != null) {
      _activeNotifier.notify();
    }
    if (cancelled) {
      return null;
    }
    final Stroke? committed = finalStroke ?? remote?.toImmutableStroke();
    if (committed == null) {
      return null;
    }
    _history.recordStroke(committed);
    return committed;
  }

  /// Discards all live remote stroke previews (e.g. upon disconnecting).
  void clearRemoteActiveStrokes() {
    if (_remoteActiveStrokes.isEmpty) {
      return;
    }
    _remoteActiveStrokes.clear();
    _activeNotifier.notify();
  }

  /// Appends an already constructed [Stroke] directly to [history].
  void addStroke(Stroke stroke) {
    _history.recordStroke(stroke);
  }

  /// Records a committed [FillOperation] into [history].
  void addFill(FillOperation fill) {
    _history.recordFill(fill);
  }

  /// Applies and records a lasso/transform [StrokeBatchOperation] into [history].
  void applyStrokeBatch(StrokeBatchOperation operation) {
    _history.recordStrokeBatch(operation);
  }

  /// Duplicates all visible strokes from [sourceLayerId] onto [targetLayerId]
  /// with fresh UUIDs and returns the recorded [StrokeBatchOperation] (if any).
  StrokeBatchOperation? duplicateStrokesForLayer({
    required String sourceLayerId,
    required String targetLayerId,
    String? authorId,
  }) {
    return _history.duplicateStrokesForLayer(
      sourceLayerId: sourceLayerId,
      targetLayerId: targetLayerId,
      authorId: authorId,
    );
  }

  /// Undoes the most recent stroke or fill for [authorId].
  HistoryOperationOutcome? undoOperation({String? authorId}) =>
      _history.undoOperation(authorId: authorId);

  /// Redoes the most recently undone stroke or fill for [authorId].
  HistoryOperationOutcome? redoOperation({String? authorId}) =>
      _history.redoOperation(authorId: authorId);

  /// Removes all strokes belonging to [layerId], cancelling any active stroke
  /// on that layer.
  void removeStrokesForLayer(String layerId) {
    if (_activeState?.layerId == layerId) {
      _activeState = null;
      _activeNotifier.notify();
    }
    _history.removeStrokesForLayer(layerId);
  }

  /// Undoes the most recent stroke for [authorId] (defaults to history's
  /// default author).
  Stroke? undo({String? authorId}) => _history.undo(authorId: authorId);

  /// Redoes the most recently undone stroke for [authorId] (defaults to
  /// history's default author).
  Stroke? redo({String? authorId}) => _history.redo(authorId: authorId);

  /// Removes all committed strokes and cancels any active stroke.
  void clear() {
    final bool hadActive =
        _activeState != null || _remoteActiveStrokes.isNotEmpty;
    _activeState = null;
    _remoteActiveStrokes.clear();
    if (hadActive) {
      _activeNotifier.notify();
    }
    _history.clear();
  }

  /// Releases internal change notifiers.
  void dispose() {
    _history.removeListener(_onHistoryChanged);
    if (_ownsHistory) {
      _history.dispose();
    }
    _committedNotifier.dispose();
    _activeNotifier.dispose();
  }
}
