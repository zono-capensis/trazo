import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../models/drawing_layer.dart';
import '../models/stroke.dart';

/// Playback speed presets for the Timelapse player.
enum TimelapseSpeed {
  x1(multiplier: 1.0, label: '1x'),
  x2(multiplier: 2.0, label: '2x'),
  x4(multiplier: 4.0, label: '4x');

  const TimelapseSpeed({required this.multiplier, required this.label});

  /// Playback speed multiplier relative to baseline duration.
  final double multiplier;

  /// Human-readable UI label.
  final String label;
}

/// Pure, immutable chronological timeline used to drive step-by-step Timelapse
/// replay of a drawing ordered by each [Stroke]'s `timestamp`.
@immutable
class TimelapseTimeline {
  /// Builds a chronologically sorted [TimelapseTimeline] from [strokes],
  /// optionally excluding strokes belonging to hidden layers when [layers] is
  /// provided.
  factory TimelapseTimeline.fromCanvas({
    required List<Stroke> strokes,
    List<DrawingLayer>? layers,
  }) {
    final Set<String>? visibleLayerIds = layers == null
        ? null
        : <String>{
            for (final DrawingLayer layer in layers)
              if (layer.isVisible && layer.opacity > 0.0) layer.id,
          };

    final List<Stroke> filtered = strokes
        .where(
          (Stroke s) =>
              s.points.isNotEmpty &&
              (visibleLayerIds == null || visibleLayerIds.contains(s.layerId)),
        )
        .toList()
      ..sort(Stroke.compareDeterministic);

    return TimelapseTimeline._(List<Stroke>.unmodifiable(filtered));
  }

  const TimelapseTimeline._(this.orderedStrokes);

  /// All replayable strokes sorted strictly in chronological order.
  final List<Stroke> orderedStrokes;

  /// Total number of strokes in the replay.
  int get totalStrokes => orderedStrokes.length;

  /// Whether the timeline contains at least one stroke.
  bool get isNotEmpty => orderedStrokes.isNotEmpty;

  /// Baseline playback duration at `1x` speed, scaled smoothly by stroke count
  /// (clamped between 2.5 s and 30 s so both small sketches and rich artworks
  /// feel crisp).
  Duration get baseDuration {
    if (orderedStrokes.isEmpty) {
      return const Duration(seconds: 2);
    }
    final int millis = (orderedStrokes.length * 320).clamp(2500, 30000);
    return Duration(milliseconds: millis);
  }

  /// Returns the number of fully or partially revealed strokes at [progress]
  /// (`0.0..1.0`).
  int visibleStrokeCountAt(double progress) {
    final double p = progress.clamp(0.0, 1.0);
    if (orderedStrokes.isEmpty || p <= 0.0) {
      return 0;
    }
    if (p >= 1.0) {
      return orderedStrokes.length;
    }
    return (p * orderedStrokes.length).ceil().clamp(1, orderedStrokes.length);
  }

  /// Returns the strokes visible at normalized [progress] (`0.0..1.0`).
  ///
  /// When [animateActiveStroke] is `true`, the frontier stroke is sliced
  /// proportionally to its fractional progress so every individual stroke
  /// animates smoothly from start to end.
  List<Stroke> strokesAtProgress(
    double progress, {
    bool animateActiveStroke = true,
  }) {
    final double p = progress.clamp(0.0, 1.0);
    final int total = orderedStrokes.length;
    if (total == 0 || p <= 0.0) {
      return const <Stroke>[];
    }
    if (p >= 1.0) {
      return orderedStrokes;
    }

    final double exactPosition = p * total;
    final int fullCount = exactPosition.floor().clamp(0, total);
    final double fractional = exactPosition - fullCount;

    if (!animateActiveStroke || fullCount >= total || fractional <= 0.0) {
      return orderedStrokes.sublist(0, fullCount);
    }

    final Stroke frontier = orderedStrokes[fullCount];
    final int pointCount = frontier.points.length;
    final int visiblePoints = math
        .max(1, (fractional * pointCount).ceil())
        .clamp(1, pointCount);

    final List<Stroke> result = <Stroke>[
      ...orderedStrokes.sublist(0, fullCount),
      visiblePoints >= pointCount
          ? frontier
          : frontier.copyWith(points: frontier.points.sublist(0, visiblePoints)),
    ];
    return result;
  }
}
