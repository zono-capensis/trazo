import 'dart:async' show Timer;

import '../models/stroke_point.dart';

/// Groups high-frequency stylus points (120Hz–240Hz) into throttled delta
/// batches (default 24 ms) so real-time network sync stays fluid without
/// saturating Wi-Fi bandwidth.
class StrokeDeltaBatcher {
  /// Creates a [StrokeDeltaBatcher].
  StrokeDeltaBatcher({
    required this.onFlush,
    this.flushInterval = const Duration(milliseconds: 24),
  });

  /// Callback invoked with `(strokeId, batchedPoints)` whenever a batch flushes.
  final void Function(String strokeId, List<StrokePoint> points) onFlush;

  /// Interval between automatic batched flushes (~16–32 ms recommended).
  final Duration flushInterval;

  final Map<String, List<StrokePoint>> _buffers = <String, List<StrokePoint>>{};
  Timer? _flushTimer;

  /// Queues [point] for [strokeId] and schedules a throttled flush if needed.
  void addPoint(String strokeId, StrokePoint point) {
    _buffers.putIfAbsent(strokeId, () => <StrokePoint>[]).add(point);
    _flushTimer ??= Timer(flushInterval, _flushAll);
  }

  /// Immediately flushes all queued points for [strokeId] (called right before
  /// emitting `stroke_end` so no trailing points are dropped).
  void flushStroke(String strokeId) {
    final List<StrokePoint>? points = _buffers.remove(strokeId);
    if (points != null && points.isNotEmpty) {
      onFlush(strokeId, List<StrokePoint>.unmodifiable(points));
    }
    if (_buffers.isEmpty) {
      _flushTimer?.cancel();
      _flushTimer = null;
    }
  }

  /// Drops any buffered points for [strokeId] without sending (e.g. cancelled).
  void discardStroke(String strokeId) {
    _buffers.remove(strokeId);
    if (_buffers.isEmpty) {
      _flushTimer?.cancel();
      _flushTimer = null;
    }
  }

  void _flushAll() {
    _flushTimer = null;
    if (_buffers.isEmpty) {
      return;
    }
    final List<MapEntry<String, List<StrokePoint>>> entries = _buffers.entries
        .toList(growable: false);
    _buffers.clear();
    for (final MapEntry<String, List<StrokePoint>> entry in entries) {
      if (entry.value.isNotEmpty) {
        onFlush(entry.key, List<StrokePoint>.unmodifiable(entry.value));
      }
    }
  }

  /// Cancels pending timers and clears buffered points.
  void dispose() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _buffers.clear();
  }
}
