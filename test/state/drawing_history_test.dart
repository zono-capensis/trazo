import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/drawing_history.dart';

Stroke _makeStroke({
  required String id,
  required String authorId,
  String layerId = DrawingLayer.defaultLayerId,
  int timestamp = 1000,
}) {
  return Stroke(
    id: id,
    authorId: authorId,
    layerId: layerId,
    points: const <StrokePoint>[
      StrokePoint(x: 10, y: 10, pressure: 0.5, tilt: 0.0, timestamp: 1000),
    ],
    color: const Color(0xFF1A1A1A),
    baseWidth: 3.5,
    brushType: BrushType.pen,
    timestamp: timestamp,
  );
}

void main() {
  group('DrawingHistory per-authorId undo/redo', () {
    test('supports basic undo, redo, and clear for default author', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'alice');
      addTearDown(history.dispose);

      expect(history.canUndo, isFalse);
      expect(history.canRedo, isFalse);
      expect(history.strokes, isEmpty);

      final Stroke s1 = _makeStroke(id: 'a1', authorId: 'alice', timestamp: 1);
      final Stroke s2 = _makeStroke(id: 'a2', authorId: 'alice', timestamp: 2);
      history.recordStroke(s1);
      history.recordStroke(s2);

      expect(history.strokes, equals(<Stroke>[s1, s2]));
      expect(history.canUndo, isTrue);
      expect(history.canRedo, isFalse);

      final Stroke? undone = history.undo();
      expect(undone, equals(s2));
      expect(history.strokes, equals(<Stroke>[s1]));
      expect(history.canUndo, isTrue);
      expect(history.canRedo, isTrue);

      final Stroke? redone = history.redo();
      expect(redone, equals(s2));
      expect(history.strokes, equals(<Stroke>[s1, s2]));
      expect(history.canRedo, isFalse);

      history.clear();
      expect(history.strokes, isEmpty);
      expect(history.canUndo, isFalse);
      expect(history.canRedo, isFalse);
    });

    test('isolates undo/redo per authorId and preserves Z-order on redo', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'alice');
      addTearDown(history.dispose);

      final Stroke a1 = _makeStroke(id: 'a1', authorId: 'alice', timestamp: 1);
      final Stroke b1 = _makeStroke(id: 'b1', authorId: 'bob', timestamp: 2);
      final Stroke a2 = _makeStroke(id: 'a2', authorId: 'alice', timestamp: 3);
      final Stroke b2 = _makeStroke(id: 'b2', authorId: 'bob', timestamp: 4);

      history.recordStroke(a1);
      history.recordStroke(b1);
      history.recordStroke(a2);
      history.recordStroke(b2);

      // Alice undoes twice -> Bob's strokes remain untouched.
      expect(history.undo(), equals(a2));
      expect(history.strokes, equals(<Stroke>[a1, b1, b2]));

      expect(history.undo(), equals(a1));
      expect(history.strokes, equals(<Stroke>[b1, b2]));

      // Alice has nothing left to undo, even though Bob still has strokes.
      expect(history.canUndo, isFalse);
      expect(history.undo(), isNull);
      expect(history.canUndoFor('bob'), isTrue);
      expect(history.canRedo, isTrue);

      // Alice redoes both -> restored in their exact original Z-order!
      expect(history.redo(), equals(a1));
      expect(history.strokes, equals(<Stroke>[a1, b1, b2]));

      expect(history.redo(), equals(a2));
      expect(history.strokes, equals(<Stroke>[a1, b1, a2, b2]));
    });

    test('recording a new stroke clears only that author redo stack', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'alice');
      addTearDown(history.dispose);

      final Stroke a1 = _makeStroke(id: 'a1', authorId: 'alice', timestamp: 1);
      final Stroke b1 = _makeStroke(id: 'b1', authorId: 'bob', timestamp: 2);
      final Stroke a2 = _makeStroke(id: 'a2', authorId: 'alice', timestamp: 3);

      history.recordStroke(a1);
      history.recordStroke(b1);

      // Both authors undo their latest stroke.
      history.undo(authorId: 'alice');
      history.undo(authorId: 'bob');
      expect(history.canRedoFor('alice'), isTrue);
      expect(history.canRedoFor('bob'), isTrue);

      // Alice draws a new stroke -> clears Alice's redo stack only.
      history.recordStroke(a2);
      expect(history.canRedoFor('alice'), isFalse);
      expect(history.canRedoFor('bob'), isTrue);

      // Bob can still redo his stroke cleanly.
      expect(history.redo(authorId: 'bob'), equals(b1));
      expect(history.strokes, equals(<Stroke>[b1, a2]));
    });

    test('preserves stroke layerId on undo/redo and prunes deleted layers', () {
      final DrawingHistory history = DrawingHistory(defaultAuthorId: 'alice');
      addTearDown(history.dispose);

      final Stroke aLayer1 = _makeStroke(
        id: 'a-l1',
        authorId: 'alice',
        layerId: 'layer-1',
        timestamp: 1,
      );
      final Stroke bLayer2 = _makeStroke(
        id: 'b-l2',
        authorId: 'bob',
        layerId: 'layer-2',
        timestamp: 2,
      );
      final Stroke aLayer2 = _makeStroke(
        id: 'a-l2',
        authorId: 'alice',
        layerId: 'layer-2',
        timestamp: 3,
      );

      history.recordStroke(aLayer1);
      history.recordStroke(bLayer2);
      history.recordStroke(aLayer2);

      // Alice undoes her stroke on layer-2 without touching Bob or layer-1.
      final Stroke? undone = history.undo();
      expect(undone?.id, equals('a-l2'));
      expect(undone?.layerId, equals('layer-2'));
      expect(history.strokes, equals(<Stroke>[aLayer1, bLayer2]));

      // Redoing restores the stroke onto layer-2.
      final Stroke? redone = history.redo();
      expect(redone?.layerId, equals('layer-2'));
      expect(history.strokes, equals(<Stroke>[aLayer1, bLayer2, aLayer2]));

      // Removing layer-2 prunes both authors' strokes on layer-2 only.
      history.removeStrokesForLayer('layer-2');
      expect(history.strokes, equals(<Stroke>[aLayer1]));
      expect(history.canUndoFor('alice'), isTrue);
      expect(history.canUndoFor('bob'), isFalse);
    });
  });
}
