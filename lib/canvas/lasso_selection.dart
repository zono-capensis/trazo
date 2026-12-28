import 'dart:collection' show UnmodifiableListView, UnmodifiableSetView;
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/stroke.dart';
import '../models/stroke_point.dart';
import '../models/stroke_transform.dart';

/// Interactive hit-test targets on the selection transform bounding box.
enum TransformHandleHit {
  none,
  move,
  scaleTopLeft,
  scaleTopRight,
  scaleBottomRight,
  scaleBottomLeft,
  rotate;

  /// Whether this hit corresponds to one of the four corner scale handles.
  bool get isScaleCorner =>
      this == scaleTopLeft ||
      this == scaleTopRight ||
      this == scaleBottomRight ||
      this == scaleBottomLeft;
}

/// Pure computational geometry utilities for freehand lasso polygon selection
/// and rotated/scaled bounding-box hit testing.
class LassoGeometry {
  const LassoGeometry._();

  /// Distance (in scene pixels, divided by viewport scale when rendered) from
  /// the top-center of the bounding box to the rotation handle stem.
  static const double defaultRotateStemLength = 34.0;

  /// Standard ray-casting point-in-polygon test (even-odd rule).
  ///
  /// Returns `false` when [polygon] has fewer than 3 vertices.
  static bool isPointInPolygon(Offset point, List<Offset> polygon) {
    final int n = polygon.length;
    if (n < 3) {
      return false;
    }

    bool inside = false;
    double px = point.dx;
    double py = point.dy;

    for (int i = 0, j = n - 1; i < n; j = i++) {
      final double xi = polygon[i].dx;
      final double yi = polygon[i].dy;
      final double xj = polygon[j].dx;
      final double yj = polygon[j].dy;

      final bool intersects =
          ((yi > py) != (yj > py)) &&
          (px < ((xj - xi) * (py - yi) / (yj - yi)) + xi);
      if (intersects) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Computes the tight axis-aligned bounding [Rect] of a polygon.
  static Rect? computePolygonBounds(List<Offset> polygon) {
    if (polygon.isEmpty) {
      return null;
    }
    double minX = polygon.first.dx;
    double maxX = polygon.first.dx;
    double minY = polygon.first.dy;
    double maxY = polygon.first.dy;
    for (int i = 1; i < polygon.length; i++) {
      final Offset p = polygon[i];
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  /// Computes the tight scene-space bounding [Rect] of [stroke], padded by half
  /// its nominal `baseWidth`.
  static Rect? computeStrokeBounds(Stroke stroke) {
    if (stroke.points.isEmpty) {
      return null;
    }
    double minX = stroke.points.first.x;
    double maxX = stroke.points.first.x;
    double minY = stroke.points.first.y;
    double maxY = stroke.points.first.y;
    for (int i = 1; i < stroke.points.length; i++) {
      final StrokePoint p = stroke.points[i];
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    final double pad = math.max(2.0, stroke.baseWidth * 0.5);
    return Rect.fromLTRB(minX - pad, minY - pad, maxX + pad, maxY + pad);
  }

  /// Computes the union bounding [Rect] enclosing all [strokes].
  static Rect? computeSelectionBounds(List<Stroke> strokes) {
    Rect? union;
    for (final Stroke stroke in strokes) {
      final Rect? rect = computeStrokeBounds(stroke);
      if (rect == null) {
        continue;
      }
      union = union == null ? rect : union.expandToInclude(rect);
    }
    if (union == null) {
      return null;
    }
    // Guarantee a minimum selectable box size even for single-dot strokes.
    final double width = math.max(union.width, 24.0);
    final double height = math.max(union.height, 24.0);
    return Rect.fromCenter(center: union.center, width: width, height: height);
  }

  /// Returns `true` if [stroke] intersects or falls inside [polygon].
  ///
  /// Uses a fast bounding-box rejection check followed by point-in-polygon
  /// tests on stroke vertices, segment midpoints, and stroke bounding-box
  /// center.
  static bool isStrokeInsidePolygon(Stroke stroke, List<Offset> polygon) {
    if (stroke.points.isEmpty || polygon.length < 3) {
      return false;
    }
    final Rect? polyBounds = computePolygonBounds(polygon);
    final Rect? strokeBounds = computeStrokeBounds(stroke);
    if (polyBounds == null ||
        strokeBounds == null ||
        !polyBounds.overlaps(strokeBounds)) {
      return false;
    }

    // 1. Check sampled stroke vertices.
    for (final StrokePoint pt in stroke.points) {
      if (isPointInPolygon(pt.offset, polygon)) {
        return true;
      }
    }

    // 2. Check segment midpoints (handles long 2-point QuickShape lines).
    for (int i = 0; i < stroke.points.length - 1; i++) {
      final Offset mid = Offset(
        (stroke.points[i].x + stroke.points[i + 1].x) * 0.5,
        (stroke.points[i].y + stroke.points[i + 1].y) * 0.5,
      );
      if (isPointInPolygon(mid, polygon)) {
        return true;
      }
    }

    // 3. Check stroke bounding-box center (handles strokes enclosing a lasso).
    return isPointInPolygon(strokeBounds.center, polygon);
  }

  /// Filters [strokes] (optionally restricted to [layerId], excluding erasers)
  /// to those falling inside [polygon].
  static List<Stroke> findStrokesInPolygon({
    required List<Stroke> strokes,
    required List<Offset> polygon,
    String? layerId,
    bool includeErasers = false,
  }) {
    if (polygon.length < 3 || strokes.isEmpty) {
      return const <Stroke>[];
    }
    final List<Stroke> matched = <Stroke>[];
    for (final Stroke stroke in strokes) {
      if (layerId != null && stroke.layerId != layerId) {
        continue;
      }
      if (!includeErasers && stroke.isEraser) {
        continue;
      }
      if (isStrokeInsidePolygon(stroke, polygon)) {
        matched.add(stroke);
      }
    }
    return matched;
  }

  /// Returns the 4 transformed bounding-box corners in clockwise order:
  /// `[topLeft, topRight, bottomRight, bottomLeft]`.
  ///
  /// Uses the unflipped box frame so corner handles and the top rotation stem
  /// stay consistently oriented even while the strokes inside are flipped.
  static List<Offset> transformedCorners(
    Rect bounds,
    StrokeTransform transform,
  ) {
    final StrokeTransform boxFrame = transform.copyWith(
      flipHorizontal: false,
      flipVertical: false,
    );
    return <Offset>[
      boxFrame.transformPoint(bounds.topLeft),
      boxFrame.transformPoint(bounds.topRight),
      boxFrame.transformPoint(bounds.bottomRight),
      boxFrame.transformPoint(bounds.bottomLeft),
    ];
  }

  /// Computes the scene-space position of the top rotation handle stem.
  static Offset rotationHandlePosition(
    Rect bounds,
    StrokeTransform transform, {
    double stemLength = defaultRotateStemLength,
  }) {
    final StrokeTransform boxFrame = transform.copyWith(
      flipHorizontal: false,
      flipVertical: false,
    );
    final Offset topCenter = boxFrame.transformPoint(bounds.topCenter);
    // Outward normal pointing "up" in the rotated selection frame is
    // (sin(theta), -cos(theta)).
    final double nx = math.sin(transform.rotation);
    final double ny = -math.cos(transform.rotation);
    return Offset(
      topCenter.dx + (nx * stemLength),
      topCenter.dy + (ny * stemLength),
    );
  }

  /// Hit-tests [scenePoint] against the rotation handle, the 4 corner scale
  /// handles, and the interior move region of the transformed selection box.
  static TransformHandleHit hitTestTransformBox({
    required Offset scenePoint,
    required Rect bounds,
    required StrokeTransform transform,
    double handleRadius = 22.0,
    double rotateStemLength = defaultRotateStemLength,
  }) {
    final double rSq = handleRadius * handleRadius;

    // 1. Top rotation handle has highest priority.
    final Offset rotatePos = rotationHandlePosition(
      bounds,
      transform,
      stemLength: rotateStemLength,
    );
    if ((scenePoint - rotatePos).distanceSquared <= rSq) {
      return TransformHandleHit.rotate;
    }

    // 2. Four corner proportional-scale handles.
    final List<Offset> corners = transformedCorners(bounds, transform);
    const List<TransformHandleHit> cornerHits = <TransformHandleHit>[
      TransformHandleHit.scaleTopLeft,
      TransformHandleHit.scaleTopRight,
      TransformHandleHit.scaleBottomRight,
      TransformHandleHit.scaleBottomLeft,
    ];
    for (int i = 0; i < 4; i++) {
      if ((scenePoint - corners[i]).distanceSquared <= rSq) {
        return cornerHits[i];
      }
    }

    // 3. Interior of the rotated/scaled box triggers translation (move).
    final Offset local = transform.inverseTransformPoint(scenePoint);
    if (bounds.inflate(8.0).contains(local)) {
      return TransformHandleHit.move;
    }

    return TransformHandleHit.none;
  }
}

/// Manages the interactive Lasso freehand contour, selected [Stroke]s, and live
/// non-destructive [StrokeTransform] preview prior to committing.
class LassoSelectionController extends ChangeNotifier {
  final List<Offset> _lassoPoints = <Offset>[];
  bool _isDrawingLasso = false;

  List<Stroke> _selectedStrokes = const <Stroke>[];
  Set<String> _selectedStrokeIds = const <String>{};
  Rect? _originalBounds;
  StrokeTransform _transform = const StrokeTransform();

  /// Read-only list of scene-space points forming the active freehand lasso.
  List<Offset> get lassoPoints => UnmodifiableListView<Offset>(_lassoPoints);

  /// Whether the user is currently drawing a freehand lasso contour.
  bool get isDrawingLasso => _isDrawingLasso;

  /// Currently selected original [Stroke]s on the active layer.
  List<Stroke> get selectedStrokes => _selectedStrokes;

  /// Set of IDs of currently selected strokes (skipped in static committed
  /// layer so they render cleanly with live transform on the overlay).
  Set<String> get selectedStrokeIds => _selectedStrokeIds;

  /// Untransformed bounding box enclosing [selectedStrokes] in scene space.
  Rect? get originalBounds => _originalBounds;

  /// Live interactive transform applied to [selectedStrokes].
  StrokeTransform get transform => _transform;

  /// Whether at least one stroke is currently selected.
  bool get hasSelection =>
      _selectedStrokes.isNotEmpty && _originalBounds != null;

  /// Whether either a lasso contour is being drawn or a selection is active.
  bool get isActive => _isDrawingLasso || hasSelection;

  /// Begins a new freehand lasso contour at [scenePoint], replacing any
  /// existing selection.
  void beginLasso(Offset scenePoint) {
    _selectedStrokes = const <Stroke>[];
    _selectedStrokeIds = const <String>{};
    _originalBounds = null;
    _transform = const StrokeTransform();
    _lassoPoints
      ..clear()
      ..add(scenePoint);
    _isDrawingLasso = true;
    notifyListeners();
  }

  /// Appends [scenePoint] to the active freehand lasso contour.
  void appendLassoPoint(Offset scenePoint) {
    if (!_isDrawingLasso) {
      return;
    }
    if (_lassoPoints.isNotEmpty &&
        (scenePoint - _lassoPoints.last).distanceSquared < 9.0) {
      return;
    }
    _lassoPoints.add(scenePoint);
    notifyListeners();
  }

  /// Closes the freehand lasso contour and selects all strokes on [layerId]
  /// falling inside it. Returns the matched strokes.
  List<Stroke> finishLasso({
    required List<Stroke> candidateStrokes,
    required String layerId,
  }) {
    final List<Offset> polygon = List<Offset>.from(_lassoPoints);
    _isDrawingLasso = false;
    _lassoPoints.clear();

    final List<Stroke> matched = LassoGeometry.findStrokesInPolygon(
      strokes: candidateStrokes,
      polygon: polygon,
      layerId: layerId,
    );

    if (matched.isEmpty) {
      _selectedStrokes = const <Stroke>[];
      _selectedStrokeIds = const <String>{};
      _originalBounds = null;
      _transform = const StrokeTransform();
      notifyListeners();
      return const <Stroke>[];
    }

    selectStrokes(matched);
    return matched;
  }

  /// Directly selects [strokes] and resets the interactive transform to
  /// identity centered on their bounding box.
  void selectStrokes(List<Stroke> strokes) {
    if (strokes.isEmpty) {
      clearSelection();
      return;
    }
    final Rect? bounds = LassoGeometry.computeSelectionBounds(strokes);
    if (bounds == null) {
      clearSelection();
      return;
    }
    _isDrawingLasso = false;
    _lassoPoints.clear();
    _selectedStrokes = List<Stroke>.unmodifiable(strokes);
    _selectedStrokeIds = UnmodifiableSetView<String>(
      strokes.map<String>((Stroke s) => s.id).toSet(),
    );
    _originalBounds = bounds;
    _transform = StrokeTransform.identity(pivot: bounds.center);
    notifyListeners();
  }

  /// Updates the live non-destructive transform while dragging/scaling/rotating.
  void updateTransform(StrokeTransform next) {
    if (!hasSelection || _transform == next) {
      return;
    }
    _transform = next;
    notifyListeners();
  }

  /// Toggles horizontal mirroring of the active selection across its center.
  void toggleFlipHorizontal() {
    if (!hasSelection) {
      return;
    }
    _transform = _transform.copyWith(
      flipHorizontal: !_transform.flipHorizontal,
    );
    notifyListeners();
  }

  /// Toggles vertical mirroring of the active selection across its center.
  void toggleFlipVertical() {
    if (!hasSelection) {
      return;
    }
    _transform = _transform.copyWith(
      flipVertical: !_transform.flipVertical,
    );
    notifyListeners();
  }

  /// Materializes real transformed [Stroke]s using [transform].
  List<Stroke> buildTransformedStrokes() {
    if (!hasSelection) {
      return const <Stroke>[];
    }
    return _selectedStrokes
        .map<Stroke>((Stroke s) => _transform.applyToStroke(s))
        .toList(growable: false);
  }

  /// Materializes duplicated [Stroke]s with fresh UUIDs, updated timestamps,
  /// and an optional visual [offset] so duplicates appear cleanly offset.
  List<Stroke> buildDuplicatedStrokes({
    required String authorId,
    Offset offset = const Offset(24.0, 24.0),
  }) {
    if (!hasSelection) {
      return const <Stroke>[];
    }
    final StrokeTransform dupTransform = _transform.copyWith(
      translateX: _transform.translateX + offset.dx,
      translateY: _transform.translateY + offset.dy,
    );
    final int baseTs = DateTime.now().microsecondsSinceEpoch;
    return List<Stroke>.generate(_selectedStrokes.length, (int i) {
      final Stroke source = _selectedStrokes[i];
      return dupTransform
          .applyToStroke(
            source,
            newId: Stroke.generateId(),
            newTimestamp: baseTs + i,
          )
          .copyWith(authorId: authorId);
    }, growable: false);
  }

  /// Clears any active lasso contour and deselects all strokes.
  void clearSelection() {
    if (!_isDrawingLasso &&
        _lassoPoints.isEmpty &&
        _selectedStrokes.isEmpty &&
        _originalBounds == null) {
      return;
    }
    _isDrawingLasso = false;
    _lassoPoints.clear();
    _selectedStrokes = const <Stroke>[];
    _selectedStrokeIds = const <String>{};
    _originalBounds = null;
    _transform = const StrokeTransform();
    notifyListeners();
  }
}
