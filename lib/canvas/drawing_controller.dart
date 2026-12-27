import 'dart:collection' show UnmodifiableListView;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;

import '../models/stroke.dart';
import '../models/stroke_point.dart';

/// Internal mutable stroke data kept while a stroke is actively being drawn,
/// avoiding O(N^2) list copies on 120Hz+ stylus move events.
class ActiveStrokeState {
  ActiveStrokeState({
    required this.id,
    required this.authorId,
    required this.color,
    required this.baseWidth,
    required this.isEraser,
    required this.timestamp,
    required StrokePoint initialPoint,
  }) : _points = <StrokePoint>[initialPoint];

  final String id;
  final String authorId;
  final Color color;
  final double baseWidth;
  final bool isEraser;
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

  /// Materializes an immutable [Stroke] suitable for storage and serialization.
  Stroke toImmutableStroke() {
    return Stroke(
      id: id,
      authorId: authorId,
      points: _points,
      color: color,
      baseWidth: baseWidth,
      isEraser: isEraser,
      timestamp: timestamp,
    );
  }
}

class _LayerNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Manages committed and in-progress [Stroke]s with split notification channels
/// so committed and active [RepaintBoundary] layers repaint independently.
class DrawingController {
  final List<Stroke> _strokes = <Stroke>[];
  final _LayerNotifier _committedNotifier = _LayerNotifier();
  final _LayerNotifier _activeNotifier = _LayerNotifier();

  ActiveStrokeState? _activeState;

  /// Notifies only when committed strokes change (stroke finished, added,
  /// cleared). Drives the static committed strokes [RepaintBoundary].
  Listenable get committedListenable => _committedNotifier;

  /// Notifies on every active stroke update (start, point append, end, cancel).
  /// Drives the high-frequency active stroke [RepaintBoundary].
  Listenable get activeStrokeListenable => _activeNotifier;

  /// Read-only view of all committed strokes in drawing order.
  List<Stroke> get strokes => UnmodifiableListView<Stroke>(_strokes);

  /// Live mutable state of the stroke currently being drawn, if any.
  ActiveStrokeState? get activeStrokeState => _activeState;

  /// Immutable snapshot of the stroke currently being drawn, if any.
  Stroke? get activeStroke => _activeState?.toImmutableStroke();

  /// Whether a stroke is currently in progress.
  bool get hasActiveStroke => _activeState != null;

  /// Begins a new active stroke.
  void startStroke({
    required String authorId,
    required Color color,
    required double baseWidth,
    required bool isEraser,
    required StrokePoint initialPoint,
    String? id,
    int? timestamp,
  }) {
    _activeState = ActiveStrokeState(
      id: id ?? Stroke.generateId(),
      authorId: authorId,
      color: color,
      baseWidth: baseWidth,
      isEraser: isEraser,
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

  /// Commits the active stroke into [strokes] and returns the immutable
  /// [Stroke], or `null` if no stroke was active.
  Stroke? endStroke() {
    final ActiveStrokeState? current = _activeState;
    if (current == null) {
      return null;
    }
    final Stroke committed = current.toImmutableStroke();
    _activeState = null;
    _strokes.add(committed);
    _activeNotifier.notify();
    _committedNotifier.notify();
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

  /// Appends an already constructed [Stroke] directly to the committed list.
  void addStroke(Stroke stroke) {
    _strokes.add(stroke);
    _committedNotifier.notify();
  }

  /// Removes all committed strokes and cancels any active stroke.
  void clear() {
    final bool hadActive = _activeState != null;
    final bool hadCommitted = _strokes.isNotEmpty;
    _activeState = null;
    _strokes.clear();
    if (hadActive) {
      _activeNotifier.notify();
    }
    if (hadCommitted) {
      _committedNotifier.notify();
    }
  }

  /// Releases internal change notifiers.
  void dispose() {
    _committedNotifier.dispose();
    _activeNotifier.dispose();
  }
}
