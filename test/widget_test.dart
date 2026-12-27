import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trazo/canvas/canvas.dart';
import 'package:trazo/main.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/widgets/widgets.dart';

void main() {
  group('TrazoApp floating toolbar & tools UI', () {
    testWidgets('renders toolbar controls and toggles Solo lápiz mode', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const TrazoApp());

      expect(find.byType(DrawingCanvas), findsOneWidget);
      expect(find.byType(FloatingToolbar), findsOneWidget);
      expect(find.byKey(const Key('brush_pen')), findsOneWidget);
      expect(find.byKey(const Key('brush_pencil')), findsOneWidget);
      expect(find.byKey(const Key('brush_marker')), findsOneWidget);
      expect(find.byKey(const Key('brush_eraser')), findsOneWidget);
      expect(find.byKey(const Key('color_picker_button')), findsOneWidget);
      expect(find.byKey(const Key('stroke_settings_button')), findsOneWidget);
      expect(find.byKey(const Key('undo_button')), findsOneWidget);
      expect(find.byKey(const Key('redo_button')), findsOneWidget);
      expect(find.byKey(const Key('clear_canvas_button')), findsOneWidget);
      expect(find.text('Solo lápiz'), findsOneWidget);
      expect(find.byIcon(Icons.edit), findsOneWidget);

      await tester.tap(find.byKey(const Key('stylus_only_toggle')));
      await tester.pump();

      expect(find.byIcon(Icons.touch_app), findsOneWidget);
    });

    testWidgets(
      'opens color picker, parses HEX, updates recent colors, and adjusts stroke settings',
      (WidgetTester tester) async {
        await tester.pumpWidget(const TrazoApp());

        // Open color picker and enter a custom HEX color.
        await tester.tap(find.byKey(const Key('color_picker_button')));
        await tester.pumpAndSettle();

        expect(find.byType(ColorPickerPanel), findsOneWidget);
        expect(find.byKey(const Key('quick_palette_grid')), findsOneWidget);
        expect(find.byKey(const Key('recent_colors_row')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('color_hex_input')),
          'FF3366',
        );
        await tester.pump();

        final DrawingCanvas canvasAfterHex = tester.widget<DrawingCanvas>(
          find.byType(DrawingCanvas),
        );
        expect(canvasAfterHex.strokeColor, equals(const Color(0xFFFF3366)));

        // Switch to stroke settings popover and verify sliders exist.
        await tester.tap(find.byKey(const Key('stroke_settings_button')));
        await tester.pumpAndSettle();

        expect(find.byType(StrokeSettingsPanel), findsOneWidget);
        expect(find.byKey(const Key('stroke_width_slider')), findsOneWidget);
        expect(find.byKey(const Key('stroke_opacity_slider')), findsOneWidget);

        // Select marker brush from toolbar.
        await tester.tap(find.byKey(const Key('brush_marker')));
        await tester.pump();

        final DrawingCanvas canvasAfterMarker = tester.widget<DrawingCanvas>(
          find.byType(DrawingCanvas),
        );
        expect(canvasAfterMarker.brushType, equals(BrushType.marker));
      },
    );

    testWidgets('supports undo, redo, and clear canvas from toolbar', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const TrazoApp());

      // Draw a stroke with stylus below the toolbar.
      final TestGesture stylus = await tester.startGesture(
        const Offset(200, 300),
        kind: PointerDeviceKind.stylus,
      );
      await stylus.moveTo(const Offset(320, 340));
      await stylus.up();
      await tester.pump();

      DrawingCanvas canvasWidget() =>
          tester.widget<DrawingCanvas>(find.byType(DrawingCanvas));

      expect(canvasWidget().controller!.strokes, hasLength(1));

      // Undo removes the stroke.
      await tester.tap(find.byKey(const Key('undo_button')));
      await tester.pump();
      expect(canvasWidget().controller!.strokes, isEmpty);

      // Redo restores the stroke.
      await tester.tap(find.byKey(const Key('redo_button')));
      await tester.pump();
      expect(canvasWidget().controller!.strokes, hasLength(1));

      // Clear canvas with confirmation dialog.
      await tester.tap(find.byKey(const Key('clear_canvas_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_clear_button')));
      await tester.pumpAndSettle();

      expect(canvasWidget().controller!.strokes, isEmpty);
    });
  });

  group('DrawingCanvas input & palm rejection', () {
    testWidgets('rejects finger/palm touches in stylus-only mode', (
      WidgetTester tester,
    ) async {
      final DrawingController controller = DrawingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DrawingCanvas(
              controller: controller,
              stylusOnly: true,
            ),
          ),
        ),
      );

      final TestGesture finger = await tester.startGesture(
        const Offset(100, 100),
        kind: PointerDeviceKind.touch,
      );
      await finger.moveTo(const Offset(200, 150));
      await finger.up();
      await tester.pump();

      expect(controller.strokes, isEmpty);
      expect(controller.hasActiveStroke, isFalse);
    });

    testWidgets(
      'captures brush type, opacity, and invertedStylus automatic eraser',
      (WidgetTester tester) async {
        final DrawingController controller = DrawingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DrawingCanvas(
                controller: controller,
                stylusOnly: true,
                authorId: 'spen-user',
                brushType: BrushType.pencil,
                opacity: 0.75,
                baseWidth: 5.0,
              ),
            ),
          ),
        );

        // Draw with stylus using pencil brush.
        final TestGesture stylus = await tester.startGesture(
          const Offset(50, 50),
          kind: PointerDeviceKind.stylus,
        );
        await stylus.moveTo(const Offset(100, 80));
        await stylus.moveTo(const Offset(160, 110));
        await stylus.up();
        await tester.pump();

        expect(controller.strokes, hasLength(1));
        expect(controller.strokes.first.brushType, equals(BrushType.pencil));
        expect(controller.strokes.first.opacity, equals(0.75));
        expect(controller.strokes.first.isEraser, isFalse);
        expect(controller.strokes.first.authorId, equals('spen-user'));
        expect(controller.strokes.first.points.length, greaterThanOrEqualTo(3));

        // Erase automatically with invertedStylus (overrides pencil brush).
        final TestGesture eraser = await tester.startGesture(
          const Offset(80, 70),
          kind: PointerDeviceKind.invertedStylus,
        );
        await eraser.moveTo(const Offset(120, 90));
        await eraser.up();
        await tester.pump();

        expect(controller.strokes, hasLength(2));
        expect(controller.strokes.last.brushType, equals(BrushType.eraser));
        expect(controller.strokes.last.isEraser, isTrue);
      },
    );

    testWidgets('supports two-finger zoom and pan without leaving strokes', (
      WidgetTester tester,
    ) async {
      final DrawingController controller = DrawingController();
      final TransformationController transform = TransformationController();
      addTearDown(controller.dispose);
      addTearDown(transform.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DrawingCanvas(
              controller: controller,
              transformationController: transform,
              stylusOnly: true,
            ),
          ),
        ),
      );

      final TestGesture finger1 = await tester.startGesture(
        const Offset(200, 200),
        kind: PointerDeviceKind.touch,
      );
      final TestGesture finger2 = await tester.startGesture(
        const Offset(300, 200),
        kind: PointerDeviceKind.touch,
      );

      // Pinch outward (2x span).
      await finger1.moveTo(const Offset(200, 200));
      await finger2.moveTo(const Offset(400, 200));
      await finger1.up();
      await finger2.up();
      await tester.pump();

      expect(controller.strokes, isEmpty);
      expect(transform.value.getMaxScaleOnAxis(), closeTo(2.0, 0.05));
    });

    testWidgets(
      'cancels tentative touch stroke when second finger begins zoom/pan',
      (WidgetTester tester) async {
        final DrawingController controller = DrawingController();
        final TransformationController transform = TransformationController();
        addTearDown(controller.dispose);
        addTearDown(transform.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DrawingCanvas(
                controller: controller,
                transformationController: transform,
                stylusOnly: false,
              ),
            ),
          ),
        );

        final TestGesture finger1 = await tester.startGesture(
          const Offset(200, 200),
          kind: PointerDeviceKind.touch,
        );
        expect(controller.hasActiveStroke, isTrue);

        // Second finger lands -> active touch stroke must be discarded cleanly.
        final TestGesture finger2 = await tester.startGesture(
          const Offset(300, 200),
          kind: PointerDeviceKind.touch,
        );
        expect(controller.hasActiveStroke, isFalse);

        await finger2.moveTo(const Offset(350, 200));
        await finger1.up();
        await finger2.up();
        await tester.pump();

        expect(controller.strokes, isEmpty);
        expect(transform.value.getMaxScaleOnAxis(), greaterThan(1.2));
      },
    );
  });
}
