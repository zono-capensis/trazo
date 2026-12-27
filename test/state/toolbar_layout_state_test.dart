import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/state/toolbar_layout_state.dart';

void main() {
  group('ToolbarLayoutController', () {
    const Size tabletViewport = Size(1280, 800);

    test('starts docked at top with Zen mode disabled and toggles Zen cleanly', () {
      final ToolbarLayoutController controller = ToolbarLayoutController();
      addTearDown(controller.dispose);

      expect(controller.dockEdge, equals(ToolbarDockEdge.top));
      expect(controller.isVertical, isFalse);
      expect(controller.isZenMode, isFalse);

      controller.toggleZenMode();
      expect(controller.isZenMode, isTrue);

      controller.setZenMode(false);
      expect(controller.isZenMode, isFalse);
    });

    test('snaps to left, right, top, bottom edges or stays floating in center', () {
      final ToolbarLayoutController controller = ToolbarLayoutController(
        snapThreshold: 72.0,
      );
      addTearDown(controller.dispose);

      // Snap to left edge (left-handed / vertical layout).
      controller.beginDrag(const Offset(400, 100));
      expect(controller.isDragging, isTrue);
      expect(
        controller.finishDrag(const Offset(32, 400), tabletViewport),
        equals(ToolbarDockEdge.left),
      );
      expect(controller.isVertical, isTrue);

      // Snap to right edge (right-handed / vertical layout).
      expect(
        controller.finishDrag(const Offset(1250, 400), tabletViewport),
        equals(ToolbarDockEdge.right),
      );
      expect(controller.isVertical, isTrue);

      // Snap to bottom edge (horizontal layout).
      expect(
        controller.finishDrag(const Offset(640, 770), tabletViewport),
        equals(ToolbarDockEdge.bottom),
      );
      expect(controller.isVertical, isFalse);

      // Snap to top edge.
      expect(
        controller.finishDrag(const Offset(640, 24), tabletViewport),
        equals(ToolbarDockEdge.top),
      );

      // Drop near center -> remains floating and clamped inside viewport.
      controller.beginDrag(const Offset(500, 300));
      controller.updateDrag(const Offset(20, 15), tabletViewport);
      expect(
        controller.finishDrag(const Offset(620, 400), tabletViewport),
        equals(ToolbarDockEdge.floating),
      );
      expect(controller.dockEdge, equals(ToolbarDockEdge.floating));
      expect(controller.floatingOffset, equals(const Offset(520, 315)));
      expect(controller.isVertical, isFalse);
    });
  });
}
