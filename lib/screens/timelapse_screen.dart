import 'package:material_ui/material_ui.dart';

import '../canvas/stroke_painter.dart';
import '../canvas/timelapse_timeline.dart';
import '../models/drawing_layer.dart';
import '../models/layer_blend_mode.dart';
import '../models/stroke.dart';

/// Full-screen dark-mode Timelapse player that replays the creation of the
/// drawing step by step using each [Stroke]'s `timestamp`, with Play/Pause,
/// `1x`/`2x`/`4x` speed selector, and an interactive progress scrubber.
class TimelapseScreen extends StatefulWidget {
  /// Creates a [TimelapseScreen].
  const TimelapseScreen({
    super.key,
    required this.layers,
    required this.strokes,
    this.title = 'Timelapse',
    this.backgroundColor = const Color(0xFFFAFAFA),
    this.autoPlay = true,
  });

  /// Ordered canvas layers for z-order and opacity compositing.
  final List<DrawingLayer> layers;

  /// Committed strokes to replay chronologically.
  final List<Stroke> strokes;

  /// Document title displayed in the top bar.
  final String title;

  /// Canvas background color.
  final Color backgroundColor;

  /// Whether playback starts automatically when opened.
  final bool autoPlay;

  @override
  State<TimelapseScreen> createState() => _TimelapseScreenState();
}

class _TimelapseScreenState extends State<TimelapseScreen>
    with SingleTickerProviderStateMixin {
  late final TimelapseTimeline _timeline;
  late final AnimationController _controller;
  TimelapseSpeed _speed = TimelapseSpeed.x1;

  @override
  void initState() {
    super.initState();
    _timeline = TimelapseTimeline.fromCanvas(
      strokes: widget.strokes,
      layers: widget.layers,
    );
    _controller = AnimationController(
      vsync: this,
      duration: _durationForSpeed(_speed),
    )..addStatusListener(_handleStatus);

    if (widget.autoPlay && _timeline.isNotEmpty) {
      _controller.forward(from: 0.0);
    }
  }

  Duration _durationForSpeed(TimelapseSpeed speed) {
    final int baseMs = _timeline.baseDuration.inMilliseconds;
    final int scaledMs = (baseMs / speed.multiplier).round().clamp(400, 30000);
    return Duration(milliseconds: scaledMs);
  }

  void _handleStatus(AnimationStatus status) {
    if (mounted) {
      setState(() {});
    }
  }

  void _togglePlayPause() {
    if (!_timeline.isNotEmpty) {
      return;
    }
    setState(() {
      if (_controller.isAnimating) {
        _controller.stop();
      } else {
        if (_controller.value >= 0.999) {
          _controller.forward(from: 0.0);
        } else {
          _controller.forward();
        }
      }
    });
  }

  void _setSpeed(TimelapseSpeed next) {
    if (_speed == next) {
      return;
    }
    final bool wasPlaying = _controller.isAnimating;
    final double currentProgress = _controller.value;
    setState(() {
      _speed = next;
      _controller.duration = _durationForSpeed(next);
    });
    if (wasPlaying) {
      _controller.forward(from: currentProgress);
    }
  }

  void _handleScrub(double value) {
    final double clamped = value.clamp(0.0, 1.0);
    if (_controller.isAnimating) {
      _controller.stop();
    }
    _controller.value = clamped;
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFF0E1015),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // Top bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.movie_creation_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Timelapse · ${widget.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('timelapse_close_button'),
                    tooltip: 'Cerrar timelapse',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),

            // Fullscreen replay canvas
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ColoredBox(
                    color: widget.backgroundColor,
                    child: _timeline.isNotEmpty
                        ? RepaintBoundary(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _TimelapseCanvasPainter(
                                timeline: _timeline,
                                layers: widget.layers,
                                progressAnimation: _controller,
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              'Dibuja algunos trazos para reproducir el timelapse.',
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),

            // Bottom transport bar (Play/Pause, Scrubber, Speed 1x/2x/4x)
            AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, _) {
                final double progress = _controller.value;
                final int shown = _timeline.visibleStrokeCountAt(progress);
                final int total = _timeline.totalStrokes;
                final bool isPlaying = _controller.isAnimating;

                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '$shown / $total trazos',
                            key: const Key('timelapse_counter_text'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              key: const Key('timelapse_scrubber'),
                              value: progress.clamp(0.0, 1.0),
                              min: 0.0,
                              max: 1.0,
                              onChanged: _timeline.isNotEmpty
                                  ? _handleScrub
                                  : null,
                            ),
                          ),
                          Text(
                            '${(progress * 100).round()}%',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          FilledButton.icon(
                            key: const Key('timelapse_play_pause_button'),
                            onPressed: _timeline.isNotEmpty
                                ? _togglePlayPause
                                : null,
                            icon: Icon(
                              isPlaying ? Icons.pause : Icons.play_arrow,
                              size: 18,
                            ),
                            label: Text(isPlaying ? 'Pausa' : 'Reproducir'),
                          ),
                          const SizedBox(width: 14),
                          ...TimelapseSpeed.values.map<Widget>((
                            TimelapseSpeed speed,
                          ) {
                            final bool selected = _speed == speed;
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: OutlinedButton(
                                key: Key('timelapse_speed_${speed.label}'),
                                onPressed: () => _setSpeed(speed),
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: selected
                                      ? colors.primaryContainer.withValues(
                                          alpha: 0.7,
                                        )
                                      : null,
                                  side: BorderSide(
                                    color: selected
                                        ? colors.primary
                                        : colors.outlineVariant,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                                child: Text(
                                  speed.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelapseCanvasPainter extends CustomPainter {
  _TimelapseCanvasPainter({
    required this.timeline,
    required this.layers,
    required this.progressAnimation,
  }) : super(repaint: progressAnimation);

  final TimelapseTimeline timeline;
  final List<DrawingLayer> layers;
  final Animation<double> progressAnimation;
  static const StrokeRenderer _renderer = StrokeRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    final List<Stroke> activeStrokes = timeline.strokesAtProgress(
      progressAnimation.value,
    );
    if (activeStrokes.isEmpty) {
      return;
    }

    final Map<String, List<Stroke>> byLayer = <String, List<Stroke>>{};
    for (final Stroke stroke in activeStrokes) {
      byLayer.putIfAbsent(stroke.layerId, () => <Stroke>[]).add(stroke);
    }

    final List<DrawingLayer> orderedLayers = List<DrawingLayer>.from(layers)
      ..sort((DrawingLayer a, DrawingLayer b) => a.order.compareTo(b.order));
    final Rect bounds = Offset.zero & size;

    for (final DrawingLayer layer in orderedLayers) {
      if (!layer.isVisible || layer.opacity <= 0.0 || layer.isTemplateLayer) {
        continue;
      }
      final List<Stroke> layerStrokes =
          byLayer[layer.id] ?? const <Stroke>[];
      if (layerStrokes.isEmpty) {
        continue;
      }

      final bool hasEraser = layerStrokes.any((Stroke s) => s.isEraser);
      final bool hasAlphaLock = layerStrokes.any((Stroke s) => s.clipToAlpha);
      final bool hasBlend = layer.blendMode != LayerBlendMode.normal;
      final bool needsSaveLayer = hasEraser || hasAlphaLock || hasBlend;

      if (needsSaveLayer) {
        canvas.saveLayer(
          bounds,
          Paint()
            ..blendMode = layer.blendMode.flutterBlendMode
            ..color = Color.fromRGBO(0, 0, 0, layer.opacity),
        );
      }

      final double bakedOpacity = needsSaveLayer ? 1.0 : layer.opacity;
      for (final Stroke stroke in layerStrokes) {
        _renderer.paintStroke(canvas, stroke, layerOpacity: bakedOpacity);
      }

      if (needsSaveLayer) {
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimelapseCanvasPainter oldDelegate) {
    return oldDelegate.timeline != timeline ||
        oldDelegate.layers != layers ||
        oldDelegate.progressAnimation != progressAnimation;
  }
}
