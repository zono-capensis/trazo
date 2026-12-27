import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trazo/canvas/canvas.dart';
import 'package:trazo/main.dart';

void main() {
  group('TrazoApp minimalist UI', () {
    testWidgets('renders fullscreen canvas and toggles Solo lápiz mode', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const TrazoApp());

      expect(find.byType(DrawingCanvas), findsOneWidget);
      expect(find.text('Solo lápiz'), findsOneWidget);
      expect(find.byIcon(Icons.edit), findsOneWidget);

      await tester.tap(find.byKey(const Key('stylus_only_toggle')));
      await tester.pump();

      expect(find.byIcon(Icons.touch_app), findsOneWidget);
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
      'captures stylus ink and invertedStylus automatic eraser strokes',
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
              ),
            ),
          ),
        );

        // Draw with stylus.
        final TestGesture stylus = await tester.startGesture(
          const Offset(50, 50),
          kind: PointerDeviceKind.stylus,
        );
        await stylus.moveTo(const Offset(100, 80));
        await stylus.moveTo(const Offset(160, 110));
        await stylus.up();
        await tester.pump();

        expect(controller.strokes, hasLength(1));
        expect(controller.strokes.first.isEraser, isFalse);
        expect(controller.strokes.first.authorId, equals('spen-user'));
        expect(controller.strokes.first.points.length, greaterThanOrEqualTo(3));

        // Erase automatically with invertedStylus.
        final TestGesture eraser = await tester.startGesture(
          const Offset(80, 70),
          kind: PointerDeviceKind.invertedStylus,
        );
        await eraser.moveTo(const Offset(120, 90));
        await eraser.up();
        await tester.pump();

        expect(controller.strokes, hasLength(2));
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

      // Pinch outward (2x span) and pan right by 50px.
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
