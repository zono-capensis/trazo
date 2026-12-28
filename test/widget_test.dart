import 'dart:io' show File;
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trazo/canvas/canvas.dart';
import 'package:trazo/export/export.dart';
import 'package:trazo/main.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/screens/timelapse_screen.dart';
import 'package:trazo/state/state.dart';
import 'package:trazo/storage/storage.dart';
import 'package:trazo/sync/sync.dart';
import 'package:trazo/widgets/widgets.dart';

class _StubCanvasExporter extends CanvasExporter {
  ExportOptions? lastOptions;
  ExportResult? lastSavedResult;

  @override
  Future<ExportResult> renderToBytes({
    required List<DrawingLayer> layers,
    required List<Stroke> strokes,
    List<FillOperation> fills = const <FillOperation>[],
    required Size logicalSize,
    required ExportOptions options,
    String documentTitle = 'trazo',
    String? activeLayerId,
    ReferenceImageCache? referenceImageCache,
    FillImageCache? fillImageCache,
  }) async {
    lastOptions = options;
    return ExportResult(
      bytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
      pixelWidth: (logicalSize.width * options.scale.factor).round(),
      pixelHeight: (logicalSize.height * options.scale.factor).round(),
      format: options.format,
      suggestedFileName: CanvasExporter.buildFileName(
        documentTitle: documentTitle,
        options: options,
      ),
    );
  }

  @override
  Future<File> saveExportToFile(ExportResult result) async {
    lastSavedResult = result;
    return File('/virtual_exports/${result.suggestedFileName}');
  }
}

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
      expect(find.byKey(const Key('eyedropper_button')), findsOneWidget);
      expect(find.byKey(const Key('stroke_settings_button')), findsOneWidget);
      expect(find.byKey(const Key('undo_button')), findsOneWidget);
      expect(find.byKey(const Key('redo_button')), findsOneWidget);
      expect(find.byKey(const Key('clear_canvas_button')), findsOneWidget);
      expect(find.byKey(const Key('projects_gallery_button')), findsOneWidget);
      expect(find.byKey(const Key('layers_panel_button')), findsOneWidget);
      expect(find.byKey(const Key('templates_panel_button')), findsOneWidget);
      expect(find.byKey(const Key('export_canvas_button')), findsOneWidget);
      expect(find.byKey(const Key('sync_session_button')), findsOneWidget);
      expect(find.byKey(const Key('zen_mode_button')), findsOneWidget);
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
        expect(
          find.byKey(const Key('stroke_stabilization_slider')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('quick_shape_toggle')), findsOneWidget);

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

    testWidgets(
      'blocks drawing on locked/hidden layers with subtle notice and supports templates & reference import',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          TrazoApp(
            onPickReferenceImage: () async => '/tmp/mock_reference.png',
          ),
        );

        DrawingCanvas canvasWidget() =>
            tester.widget<DrawingCanvas>(find.byType(DrawingCanvas));

        // Open Layers panel and create a second layer.
        await tester.tap(find.byKey(const Key('layers_panel_button')));
        await tester.pumpAndSettle();
        expect(find.byType(LayersPanel), findsOneWidget);

        await tester.tap(find.byKey(const Key('add_layer_button')));
        await tester.pump();

        final LayerManager layerManager = canvasWidget().layerManager!;
        final String secondLayerId = layerManager.activeLayerId;
        expect(layerManager.layers, hasLength(2));

        // Lock the active layer and close the panel.
        await tester.tap(find.byKey(Key('layer_lock_$secondLayerId')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('layers_panel_button')));
        await tester.pumpAndSettle();

        // Attempting to draw with stylus on locked layer must be blocked.
        final TestGesture blockedStylus = await tester.startGesture(
          const Offset(200, 320),
          kind: PointerDeviceKind.stylus,
        );
        await blockedStylus.moveTo(const Offset(280, 360));
        await blockedStylus.up();
        await tester.pump();

        expect(canvasWidget().controller!.strokes, isEmpty);
        expect(find.byKey(const Key('layer_blocked_banner')), findsOneWidget);

        // Unlock layer and draw -> stroke belongs to secondLayerId.
        layerManager.setLock(secondLayerId, false);
        await tester.pump();

        final TestGesture stylus = await tester.startGesture(
          const Offset(200, 320),
          kind: PointerDeviceKind.stylus,
        );
        await stylus.moveTo(const Offset(280, 360));
        await stylus.up();
        await tester.pump();

        expect(canvasWidget().controller!.strokes, hasLength(1));
        expect(
          canvasWidget().controller!.strokes.first.layerId,
          equals(secondLayerId),
        );

        // Open Templates panel, select isometric grid and import reference image.
        await tester.tap(find.byKey(const Key('templates_panel_button')));
        await tester.pumpAndSettle();
        expect(find.byType(TemplatesPanel), findsOneWidget);

        await tester.tap(find.byKey(const Key('template_isometric')));
        await tester.pump();
        expect(
          layerManager.activeVectorTemplateType,
          equals(CanvasTemplateType.isometric),
        );

        await tester.tap(
          find.byKey(const Key('import_reference_image_button')),
        );
        await tester.pumpAndSettle();

        expect(layerManager.referenceImageLayer, isNotNull);
        expect(layerManager.referenceImageLayer!.isLocked, isTrue);
        expect(
          find.byKey(const Key('reference_image_opacity_slider')),
          findsOneWidget,
        );

        // Advance past notice auto-dismiss timer so no pending timers remain.
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'opens session panel, creates room, shows Conectado (2/2), and renders live remote cursor',
      (WidgetTester tester) async {
        final InMemorySyncHub hub = InMemorySyncHub();
        final InMemorySyncService hostSync = InMemorySyncService(
          localAuthorId: 'samsung-tab',
          hub: hub,
        );
        final InMemorySyncService guestSync = InMemorySyncService(
          localAuthorId: 'lenovo-tab',
          hub: hub,
        );
        addTearDown(() async {
          await guestSync.dispose();
          await hostSync.dispose();
        });

        await tester.pumpWidget(
          TrazoApp(
            localAuthorId: 'samsung-tab',
            syncService: hostSync,
          ),
        );

        // Open real-time session panel.
        await tester.tap(find.byKey(const Key('sync_session_button')));
        await tester.pumpAndSettle();

        expect(find.byType(SyncSessionPanel), findsOneWidget);
        expect(find.text('Desconectado'), findsOneWidget);

        // Create room -> transitions to Conectado (1/2) and displays 6-char code.
        await tester.tap(find.byKey(const Key('create_room_button')));
        await tester.pumpAndSettle();

        final String? code = hostSync.sessionInfo.roomCode;
        expect(code, isNotNull);
        expect(code!.length, equals(6));
        expect(find.text('Conectado (1/2)'), findsOneWidget);

        // Second tablet joins -> updates status to Conectado (2/2).
        await guestSync.joinRoom(
          roomCode: code,
          serverUrl: hostSync.sessionInfo.serverUrl!,
        );
        await tester.pumpAndSettle();
        expect(find.text('Conectado (2/2)'), findsOneWidget);

        // Remote tablet sends cursor presence -> subtle cursor pill appears on canvas.
        await guestSync.send(
          SyncMessage.cursorPresence(
            roomCode: code,
            senderId: 'lenovo-tab',
            cursor: const CursorPresence(
              authorId: 'lenovo-tab',
              displayName: 'Lenovo Tab',
              color: Color(0xFFDC2626),
              x: 240,
              y: 260,
              isDrawing: true,
              isVisible: true,
              timestamp: 1000,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('remote_cursor_lenovo-tab')),
          findsOneWidget,
        );
        expect(find.text('Lenovo Tab'), findsOneWidget);

        // Disconnect cleanly and advance past cursor expiry timers.
        await tester.tap(find.byKey(const Key('disconnect_room_button')));
        await tester.pumpAndSettle();
        expect(find.text('Desconectado'), findsOneWidget);
      },
    );

    testWidgets(
      'manages local projects via ProjectsGalleryDialog (create, open, rename, delete)',
      (WidgetTester tester) async {
        final InMemoryCanvasRepository repository = InMemoryCanvasRepository();
        final OfflineSyncQueue offlineQueue = OfflineSyncQueue();
        addTearDown(offlineQueue.dispose);

        await tester.pumpWidget(
          TrazoApp(
            canvasRepository: repository,
            offlineSyncQueue: offlineQueue,
            autoSaveDebounce: const Duration(milliseconds: 30),
          ),
        );
        await tester.pumpAndSettle();

        DrawingCanvas canvasWidget() =>
            tester.widget<DrawingCanvas>(find.byType(DrawingCanvas));

        // Draw a stroke on initial project ("Lienzo 1").
        final TestGesture stylus = await tester.startGesture(
          const Offset(200, 320),
          kind: PointerDeviceKind.stylus,
        );
        await stylus.moveTo(const Offset(300, 350));
        await stylus.up();
        await tester.pump(const Duration(milliseconds: 60));

        expect(canvasWidget().controller!.strokes, hasLength(1));

        // Open gallery -> shows "Lienzo 1" with "1 trazo".
        await tester.tap(find.byKey(const Key('projects_gallery_button')));
        await tester.pumpAndSettle();

        expect(find.byType(ProjectsGalleryDialog), findsOneWidget);
        expect(find.text('Lienzo 1'), findsOneWidget);
        expect(find.textContaining('1 trazo'), findsOneWidget);

        final List<CanvasDocumentSummary> docsAfterFirst = await repository
            .listDocuments();
        final String firstId = docsAfterFirst.first.id;

        // Create a second blank canvas -> canvas becomes empty.
        await tester.tap(find.byKey(const Key('create_project_button')));
        await tester.pumpAndSettle();
        expect(canvasWidget().controller!.strokes, isEmpty);

        // Re-open gallery, rename second canvas, then switch back to first.
        await tester.tap(find.byKey(const Key('projects_gallery_button')));
        await tester.pumpAndSettle();

        final List<CanvasDocumentSummary> docsAfterSecond = await repository
            .listDocuments();
        expect(docsAfterSecond, hasLength(2));
        final String secondId = docsAfterSecond
            .firstWhere((CanvasDocumentSummary d) => d.id != firstId)
            .id;

        await tester.tap(find.byKey(Key('rename_project_$secondId')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('rename_project_input')),
          'Retrato final',
        );
        await tester.tap(find.byKey(const Key('confirm_rename_project_button')));
        await tester.pumpAndSettle();
        expect(find.text('Retrato final'), findsOneWidget);

        // Open first canvas -> stroke is restored!
        await tester.tap(find.byKey(Key('project_item_$firstId')));
        await tester.pumpAndSettle();
        expect(canvasWidget().controller!.strokes, hasLength(1));

        // Open gallery and delete the second canvas with confirmation.
        await tester.tap(find.byKey(const Key('projects_gallery_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('delete_project_$secondId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_project_button')));
        await tester.pumpAndSettle();

        expect(find.text('Retrato final'), findsNothing);
        expect(await repository.listDocuments(), hasLength(1));
      },
    );

    testWidgets(
      'supports Zen mode collapse/restore, dark theme, and ExportDialog save flow',
      (WidgetTester tester) async {
        final InMemoryCanvasRepository repository = InMemoryCanvasRepository();
        final OfflineSyncQueue offlineQueue = OfflineSyncQueue();
        final InMemorySyncService syncService = InMemorySyncService(
          localAuthorId: 'local-user',
          hub: InMemorySyncHub(),
        );
        final _StubCanvasExporter exporter = _StubCanvasExporter();
        addTearDown(() async {
          await syncService.dispose();
          offlineQueue.dispose();
        });

        await tester.pumpWidget(
          TrazoApp(
            canvasRepository: repository,
            offlineSyncQueue: offlineQueue,
            syncService: syncService,
            canvasExporter: exporter,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Enter Zen mode -> FloatingToolbar collapses, restore pill appears.
        await tester.ensureVisible(find.byKey(const Key('zen_mode_button')));
        await tester.tap(find.byKey(const Key('zen_mode_button')));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(FloatingToolbar), findsNothing);
        expect(find.byKey(const Key('exit_zen_mode_button')), findsOneWidget);

        // Exit Zen mode -> FloatingToolbar returns.
        await tester.tap(find.byKey(const Key('exit_zen_mode_button')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(FloatingToolbar), findsOneWidget);

        // Open ExportDialog, switch to JPG 2x, and save via stubbed exporter.
        await tester.ensureVisible(
          find.byKey(const Key('export_canvas_button')),
        );
        await tester.tap(find.byKey(const Key('export_canvas_button')));
        await tester.pumpAndSettle();

        expect(find.byType(ExportDialog), findsOneWidget);
        await tester.tap(find.byKey(const Key('export_format_jpg')));
        await tester.tap(find.byKey(const Key('export_scale_2x')));
        await tester.pump();
        expect(find.text('1600 × 1200 px'), findsOneWidget);

        await tester.tap(find.byKey(const Key('export_save_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(exporter.lastOptions?.format, equals(ExportFormat.jpg));
        expect(exporter.lastOptions?.scale, equals(ExportScale.x2));
        expect(exporter.lastSavedResult, isNotNull);
        expect(find.byKey(const Key('export_status_message')), findsOneWidget);
        expect(find.textContaining('.jpg'), findsOneWidget);
      },
    );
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

    testWidgets(
      'triggers undo on quick 2-finger tap and redo on quick 3-finger tap without interfering with pinch-zoom',
      (WidgetTester tester) async {
        int undoCount = 0;
        int redoCount = 0;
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
                onTwoFingerTapUndo: () => undoCount++,
                onThreeFingerTapRedo: () => redoCount++,
              ),
            ),
          ),
        );

        // Quick 2-finger tap -> undo.
        final TestGesture f1 = await tester.startGesture(
          const Offset(200, 200),
          kind: PointerDeviceKind.touch,
        );
        final TestGesture f2 = await tester.startGesture(
          const Offset(260, 200),
          kind: PointerDeviceKind.touch,
        );
        await f1.up();
        await f2.up();
        await tester.pump();
        expect(undoCount, equals(1));
        expect(redoCount, equals(0));

        // Quick 3-finger tap -> redo.
        final TestGesture r1 = await tester.startGesture(
          const Offset(200, 200),
          kind: PointerDeviceKind.touch,
        );
        final TestGesture r2 = await tester.startGesture(
          const Offset(260, 200),
          kind: PointerDeviceKind.touch,
        );
        final TestGesture r3 = await tester.startGesture(
          const Offset(320, 200),
          kind: PointerDeviceKind.touch,
        );
        await r1.up();
        await r2.up();
        await r3.up();
        await tester.pump();
        expect(undoCount, equals(1));
        expect(redoCount, equals(1));

        // 2-finger pinch-zoom (significant movement) -> must NOT trigger undo!
        final TestGesture z1 = await tester.startGesture(
          const Offset(200, 200),
          kind: PointerDeviceKind.touch,
        );
        final TestGesture z2 = await tester.startGesture(
          const Offset(300, 200),
          kind: PointerDeviceKind.touch,
        );
        await z2.moveTo(const Offset(420, 200));
        await z1.up();
        await z2.up();
        await tester.pump();

        expect(undoCount, equals(1));
        expect(transform.value.getMaxScaleOnAxis(), greaterThan(1.5));
      },
    );

    testWidgets(
      'rotates canvas freely with two fingers without drawing or triggering undo and snaps QuickShape on stylus hold',
      (WidgetTester tester) async {
        int undoCount = 0;
        QuickShapeType? snappedType;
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
                quickShapeEnabled: true,
                quickShapeHoldDuration: const Duration(milliseconds: 120),
                onTwoFingerTapUndo: () => undoCount++,
                onQuickShapeSnapped: (QuickShapeType type) => snappedType = type,
              ),
            ),
          ),
        );

        // 1. Two-finger twist rotates viewport by ~90° without drawing or undo.
        final TestGesture f1 = await tester.startGesture(
          const Offset(250, 250),
          kind: PointerDeviceKind.touch,
        );
        final TestGesture f2 = await tester.startGesture(
          const Offset(350, 250),
          kind: PointerDeviceKind.touch,
        );
        await f2.moveTo(const Offset(320, 320));
        await f2.moveTo(const Offset(250, 350));
        await f1.up();
        await f2.up();
        await tester.pump();

        expect(controller.strokes, isEmpty);
        expect(undoCount, equals(0));
        expect(
          ViewportMath.extractRotationDegrees(transform.value).abs(),
          greaterThan(25.0),
        );

        // Reset viewport to identity for QuickShape test.
        transform.value = Matrix4.identity();

        // 2. Draw a roughly straight line with stylus and hold still for 150ms.
        final TestGesture stylus = await tester.startGesture(
          const Offset(100, 150),
          kind: PointerDeviceKind.stylus,
        );
        for (int i = 1; i <= 8; i++) {
          await stylus.moveTo(Offset(100.0 + (i * 25.0), 150.0 + (i.isEven ? 2 : -2)));
        }
        await tester.pump(const Duration(milliseconds: 180));
        await stylus.up();
        await tester.pump();

        expect(snappedType, equals(QuickShapeType.line));
        expect(controller.strokes, hasLength(1));
        expect(controller.strokes.first.points, hasLength(2));
      },
    );

    testWidgets(
      'commits mirrored strokes under vertical symmetry and stamps clipToAlpha when active layer has alphaLock',
      (WidgetTester tester) async {
        final DrawingController controller = DrawingController();
        final LayerManager layers = LayerManager();
        layers.setAlphaLock(layers.activeLayerId, true);
        addTearDown(() {
          controller.dispose();
          layers.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DrawingCanvas(
                controller: controller,
                layerManager: layers,
                stylusOnly: true,
                symmetryMode: SymmetryMode.vertical,
              ),
            ),
          ),
        );

        final TestGesture stylus = await tester.startGesture(
          const Offset(260, 220),
          kind: PointerDeviceKind.stylus,
        );
        await stylus.moveTo(const Offset(310, 270));
        await stylus.up();
        await tester.pump();

        expect(controller.strokes, hasLength(2));
        expect(controller.strokes[0].clipToAlpha, isTrue);
        expect(controller.strokes[1].clipToAlpha, isTrue);
        expect(controller.strokes[1].id, endsWith('_sym_1'));
      },
    );

    testWidgets(
      'opens fill tolerance, symmetry panel, and layer alpha-lock / blend mode controls in TrazoApp',
      (WidgetTester tester) async {
        final InMemoryCanvasRepository repository = InMemoryCanvasRepository();
        final OfflineSyncQueue offlineQueue = OfflineSyncQueue();
        addTearDown(offlineQueue.dispose);

        await tester.pumpWidget(
          TrazoApp(
            canvasRepository: repository,
            offlineSyncQueue: offlineQueue,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // 1. Activate fill tool (1st tap), then open FillSettingsPanel (2nd tap).
        await tester.ensureVisible(find.byKey(const Key('tool_fill_button')));
        await tester.tap(find.byKey(const Key('tool_fill_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tool_fill_button')));
        await tester.pumpAndSettle();

        expect(find.byType(FillSettingsPanel), findsOneWidget);
        expect(find.byKey(const Key('fill_tolerance_slider')), findsOneWidget);

        // 2. Open SymmetryPanel and switch to Radial symmetry.
        await tester.ensureVisible(
          find.byKey(const Key('symmetry_panel_button')),
        );
        await tester.tap(find.byKey(const Key('symmetry_panel_button')));
        await tester.pumpAndSettle();

        expect(find.byType(SymmetryPanel), findsOneWidget);
        await tester.tap(find.byKey(const Key('symmetry_radial')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('radial_axes_8')), findsOneWidget);

        // 3. Open LayersPanel and toggle Alpha Lock & Blend Mode.
        await tester.ensureVisible(
          find.byKey(const Key('layers_panel_button')),
        );
        await tester.tap(find.byKey(const Key('layers_panel_button')));
        await tester.pumpAndSettle();

        expect(find.byType(LayersPanel), findsOneWidget);
        await tester.tap(
          find.byKey(
            const Key('layer_alpha_lock_${DrawingLayer.defaultLayerId}'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('layer_blend_mode_dropdown')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'selects strokes with lasso tool, drags to move, confirms into Undo/Redo, duplicates, and deletes',
      (WidgetTester tester) async {
        final InMemoryCanvasRepository repository = InMemoryCanvasRepository();
        final OfflineSyncQueue offlineQueue = OfflineSyncQueue();
        addTearDown(offlineQueue.dispose);

        await tester.pumpWidget(
          TrazoApp(
            canvasRepository: repository,
            offlineSyncQueue: offlineQueue,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        DrawingCanvas canvasWidget() =>
            tester.widget<DrawingCanvas>(find.byType(DrawingCanvas));

        // 1. Draw a horizontal stroke near (200..260, 260) with stylus.
        final TestGesture draw = await tester.startGesture(
          const Offset(200, 260),
          kind: PointerDeviceKind.stylus,
        );
        await draw.moveTo(const Offset(260, 260));
        await draw.up();
        await tester.pump();

        expect(canvasWidget().controller!.strokes, hasLength(1));
        final double origX = canvasWidget().controller!.strokes.first.points.first.x;

        // 2. Activate Lasso tool.
        await tester.ensureVisible(find.byKey(const Key('tool_lasso_button')));
        await tester.tap(find.byKey(const Key('tool_lasso_button')));
        await tester.pump();

        // 3. Draw a closed freehand lasso box around the stroke.
        final TestGesture lasso = await tester.startGesture(
          const Offset(160, 210),
          kind: PointerDeviceKind.stylus,
        );
        await lasso.moveTo(const Offset(300, 210));
        await lasso.moveTo(const Offset(300, 310));
        await lasso.moveTo(const Offset(160, 310));
        await lasso.moveTo(const Offset(160, 210));
        await lasso.up();
        await tester.pump(const Duration(milliseconds: 40));

        expect(find.byType(SelectionActionBar), findsOneWidget);
        expect(find.text('1 trazo'), findsOneWidget);

        // 4. Drag inside bounding box by (+50, +30) to translate.
        final TestGesture dragMove = await tester.startGesture(
          const Offset(230, 260),
          kind: PointerDeviceKind.stylus,
        );
        await dragMove.moveTo(const Offset(280, 290));
        await dragMove.up();
        await tester.pump(const Duration(milliseconds: 40));

        // 5. Confirm transform -> stroke coordinates update & action bar closes.
        await tester.tap(find.byKey(const Key('selection_confirm_button')));
        await tester.pump(const Duration(milliseconds: 40));

        expect(find.byType(SelectionActionBar), findsNothing);
        expect(
          canvasWidget().controller!.strokes.first.points.first.x,
          closeTo(origX + 50.0, 2.0),
        );

        // 6. Undo -> reverts stroke back to original X position!
        await tester.ensureVisible(find.byKey(const Key('undo_button')));
        await tester.tap(find.byKey(const Key('undo_button')));
        await tester.pump(const Duration(milliseconds: 40));
        expect(
          canvasWidget().controller!.strokes.first.points.first.x,
          closeTo(origX, 1.0),
        );

        // 7. Re-select stroke, duplicate it -> 2 strokes, then delete duplicate -> 1 stroke.
        final TestGesture lasso2 = await tester.startGesture(
          const Offset(160, 210),
          kind: PointerDeviceKind.stylus,
        );
        await lasso2.moveTo(const Offset(300, 210));
        await lasso2.moveTo(const Offset(300, 310));
        await lasso2.moveTo(const Offset(160, 310));
        await lasso2.up();
        await tester.pump(const Duration(milliseconds: 40));

        await tester.tap(find.byKey(const Key('selection_duplicate_button')));
        await tester.pump(const Duration(milliseconds: 40));
        expect(canvasWidget().controller!.strokes, hasLength(2));

        await tester.tap(find.byKey(const Key('selection_delete_button')));
        await tester.pump(const Duration(milliseconds: 40));
        expect(canvasWidget().controller!.strokes, hasLength(1));
        expect(find.byType(SelectionActionBar), findsNothing);
      },
    );

    testWidgets(
      'blocks editing on another user personal layer, duplicates layer with strokes, flips selection H/V, and shares local canvas in room',
      (WidgetTester tester) async {
        // 1. Direct DrawingCanvas permission check on another user's personal layer.
        LayerDrawBlockReason? blockedReason;
        final DrawingController isolatedCtrl = DrawingController();
        final LayerManager isolatedLayers = LayerManager(
          initialLayers: const <DrawingLayer>[
            DrawingLayer(
              id: DrawingLayer.defaultLayerId,
              name: 'Capa de Ana',
              order: 0,
              ownerId: 'ana-tab',
              isShared: false,
            ),
          ],
        );
        addTearDown(() {
          isolatedCtrl.dispose();
          isolatedLayers.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DrawingCanvas(
                controller: isolatedCtrl,
                layerManager: isolatedLayers,
                authorId: 'lenovo-tab',
                stylusOnly: true,
                onDrawBlocked: (LayerDrawBlockReason r) => blockedReason = r,
              ),
            ),
          ),
        );

        final TestGesture blockedStylus = await tester.startGesture(
          const Offset(200, 200),
          kind: PointerDeviceKind.stylus,
        );
        await blockedStylus.moveTo(const Offset(260, 230));
        await blockedStylus.up();
        await tester.pump();

        expect(isolatedCtrl.strokes, isEmpty);
        expect(blockedReason, equals(LayerDrawBlockReason.personalLayer));

        // 2. Full TrazoApp: draw stroke, flip H via SelectionActionBar,
        //    toggle personal/shared + duplicate layer, and share canvas in room.
        final InMemoryCanvasRepository repository = InMemoryCanvasRepository();
        final OfflineSyncQueue offlineQueue = OfflineSyncQueue();
        final InMemorySyncHub hub = InMemorySyncHub();
        final InMemorySyncService hostSync = InMemorySyncService(
          localAuthorId: 'samsung-tab',
          hub: hub,
        );
        final InMemorySyncService guestSync = InMemorySyncService(
          localAuthorId: 'lenovo-tab',
          hub: hub,
        );
        final DrawingController guestCtrl = DrawingController(
          defaultAuthorId: 'lenovo-tab',
        );
        final LayerManager guestLayers = LayerManager();
        final CanvasSyncCoordinator guestCoord = CanvasSyncCoordinator(
          syncService: guestSync,
          drawingController: guestCtrl,
          layerManager: guestLayers,
        );
        addTearDown(() async {
          guestCoord.dispose();
          guestCtrl.dispose();
          guestLayers.dispose();
          await guestSync.dispose();
          await hostSync.dispose();
          offlineQueue.dispose();
        });

        await tester.pumpWidget(
          TrazoApp(
            localAuthorId: 'samsung-tab',
            canvasRepository: repository,
            offlineSyncQueue: offlineQueue,
            syncService: hostSync,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        DrawingCanvas canvasWidget() =>
            tester.widget<DrawingCanvas>(find.byType(DrawingCanvas));

        // Draw asymmetric diagonal stroke from (200, 240) to (280, 280).
        final TestGesture strokeDraw = await tester.startGesture(
          const Offset(200, 240),
          kind: PointerDeviceKind.stylus,
        );
        await strokeDraw.moveTo(const Offset(280, 280));
        await strokeDraw.up();
        await tester.pump();

        final double x0Before =
            canvasWidget().controller!.strokes.first.points.first.x;
        final double x1Before =
            canvasWidget().controller!.strokes.first.points.last.x;
        expect(x0Before, lessThan(x1Before));

        // Select stroke with Lasso and flip horizontally.
        await tester.ensureVisible(find.byKey(const Key('tool_lasso_button')));
        await tester.tap(find.byKey(const Key('tool_lasso_button')));
        await tester.pump();

        final TestGesture lasso = await tester.startGesture(
          const Offset(160, 200),
          kind: PointerDeviceKind.stylus,
        );
        await lasso.moveTo(const Offset(320, 200));
        await lasso.moveTo(const Offset(320, 320));
        await lasso.moveTo(const Offset(160, 320));
        await lasso.up();
        await tester.pump(const Duration(milliseconds: 40));

        await tester.tap(find.byKey(const Key('selection_flip_h_button')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tap(find.byKey(const Key('selection_confirm_button')));
        await tester.pump(const Duration(milliseconds: 40));

        // After horizontal flip, first point's X is now greater than last point's X!
        final double x0After =
            canvasWidget().controller!.strokes.first.points.first.x;
        final double x1After =
            canvasWidget().controller!.strokes.first.points.last.x;
        expect(x0After, greaterThan(x1After));

        // Open LayersPanel: toggle personal ("Solo mía") and duplicate layer.
        await tester.ensureVisible(find.byKey(const Key('layers_panel_button')));
        await tester.tap(find.byKey(const Key('layers_panel_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(
            const Key('layer_share_toggle_${DrawingLayer.defaultLayerId}'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Solo mía'), findsOneWidget);

        await tester.tap(find.byKey(const Key('duplicate_layer_button')));
        await tester.pumpAndSettle();
        expect(canvasWidget().layerManager!.layers, hasLength(2));
        expect(canvasWidget().controller!.strokes, hasLength(2));
        expect(find.text('Capa 1 (copia)'), findsOneWidget);

        // Open SyncSessionPanel and share current local canvas in a room.
        await tester.ensureVisible(find.byKey(const Key('sync_session_button')));
        await tester.tap(find.byKey(const Key('sync_session_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('share_canvas_in_room_button')));
        await tester.pumpAndSettle();

        final String code = hostSync.sessionInfo.roomCode!;
        await guestSync.joinRoom(
          roomCode: code,
          serverUrl: hostSync.sessionInfo.serverUrl!,
        );
        await tester.pump(const Duration(milliseconds: 60));

        // Second tablet receives both layers (including personal ownership) and both strokes!
        expect(guestLayers.layers, hasLength(2));
        expect(guestCtrl.strokes, hasLength(2));

        // Advance past status notice auto-dismiss timer cleanly.
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'supports airbrush tool, saved color palettes, SVG active-layer export options, and Timelapse playback',
      (WidgetTester tester) async {
        final InMemoryCanvasRepository repository = InMemoryCanvasRepository();
        final InMemoryColorPaletteRepository paletteRepo =
            InMemoryColorPaletteRepository();
        final OfflineSyncQueue offlineQueue = OfflineSyncQueue();
        final _StubCanvasExporter exporter = _StubCanvasExporter();
        addTearDown(offlineQueue.dispose);

        await tester.pumpWidget(
          TrazoApp(
            canvasRepository: repository,
            paletteRepository: paletteRepo,
            offlineSyncQueue: offlineQueue,
            canvasExporter: exporter,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        DrawingCanvas canvasWidget() =>
            tester.widget<DrawingCanvas>(find.byType(DrawingCanvas));

        // 1. Select Airbrush tool and draw a stroke.
        await tester.ensureVisible(find.byKey(const Key('brush_airbrush')));
        await tester.tap(find.byKey(const Key('brush_airbrush')));
        await tester.pump();

        final TestGesture airStylus = await tester.startGesture(
          const Offset(200, 260),
          kind: PointerDeviceKind.stylus,
        );
        await airStylus.moveTo(const Offset(290, 290));
        await airStylus.up();
        await tester.pump();

        expect(canvasWidget().controller!.strokes, hasLength(1));
        expect(
          canvasWidget().controller!.strokes.first.brushType,
          equals(BrushType.airbrush),
        );

        // 2. Open ColorPickerPanel, create a saved palette, and verify persistence.
        await tester.ensureVisible(
          find.byKey(const Key('color_picker_button')),
        );
        await tester.tap(find.byKey(const Key('color_picker_button')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('create_palette_button')),
        );
        await tester.tap(find.byKey(const Key('create_palette_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('new_palette_name_input')),
          'Paisaje',
        );
        await tester.tap(
          find.byKey(const Key('confirm_create_palette_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Paisaje'), findsOneWidget);
        expect(await paletteRepo.loadPalettes(), hasLength(1));

        // 3. Open ExportDialog, choose SVG + Active layer only, and save via stub.
        await tester.ensureVisible(
          find.byKey(const Key('export_canvas_button')),
        );
        await tester.tap(find.byKey(const Key('export_canvas_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('export_format_svg')));
        await tester.tap(find.byKey(const Key('export_scope_active')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('export_save_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(exporter.lastOptions?.format, equals(ExportFormat.svg));
        expect(
          exporter.lastOptions?.layerScope,
          equals(ExportLayerScope.activeLayerOnly),
        );
        expect(find.textContaining('.svg'), findsOneWidget);

        // Close ExportDialog.
        await tester.tap(find.byTooltip('Cerrar'));
        await tester.pumpAndSettle();

        // 4. Open Timelapse player, switch speed to 4x, pause, scrub, and close.
        await tester.ensureVisible(find.byKey(const Key('timelapse_button')));
        await tester.tap(find.byKey(const Key('timelapse_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(TimelapseScreen), findsOneWidget);
        await tester.tap(find.byKey(const Key('timelapse_speed_4x')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const Key('timelapse_play_pause_button')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const Key('timelapse_close_button')));
        await tester.pumpAndSettle();

        expect(find.byType(TimelapseScreen), findsNothing);
      },
    );
  });
}
