import 'dart:io' show Directory, File;
import 'dart:ui' show Color, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:trazo/export/export.dart';
import 'package:trazo/models/models.dart';

class _FakeShareDelegate implements ExportShareDelegate {
  String? lastFilePath;
  String? lastMimeType;
  String? lastSubject;

  @override
  Future<void> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
  }) async {
    lastFilePath = filePath;
    lastMimeType = mimeType;
    lastSubject = subject;
  }
}

Stroke _dotStroke({
  required String id,
  required String layerId,
  required double x,
  required double y,
  required Color color,
  double width = 16.0,
}) {
  return Stroke(
    id: id,
    authorId: 'tester',
    layerId: layerId,
    points: <StrokePoint>[
      StrokePoint(x: x, y: y, pressure: 0.8, tilt: 0.0, timestamp: 100),
    ],
    color: color,
    baseWidth: width,
    brushType: BrushType.pen,
    opacity: 1.0,
    timestamp: 100,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ExportOptions & filename generation', () {
    test('forces opaque background for JPG while allowing transparent PNG', () {
      const ExportOptions pngTransparent = ExportOptions(
        format: ExportFormat.png,
        includeBackground: false,
      );
      const ExportOptions jpgTransparentRequest = ExportOptions(
        format: ExportFormat.jpg,
        includeBackground: false,
      );

      expect(pngTransparent.effectiveIncludeBackground, isFalse);
      expect(jpgTransparentRequest.effectiveIncludeBackground, isTrue);

      final String fileName = CanvasExporter.buildFileName(
        documentTitle: 'Mi Boceto #1!',
        options: const ExportOptions(
          format: ExportFormat.jpg,
          scale: ExportScale.x2,
        ),
        timestamp: DateTime.utc(2026, 12, 27, 11, 30, 5),
      );
      expect(fileName, equals('mi_boceto_1_2x_20261227_113005.jpg'));
    });
  });

  group('CanvasExporter offscreen rendering & file export', () {
    late Directory tempDir;
    late _FakeShareDelegate fakeShare;
    late CanvasExporter exporter;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('trazo_export_test_');
      fakeShare = _FakeShareDelegate();
      exporter = CanvasExporter(
        directoryProvider: () async => tempDir,
        shareDelegate: fakeShare,
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'renders visible layers, skips hidden layers, supports transparent PNG and 2x scale',
      () async {
        const List<DrawingLayer> layers = <DrawingLayer>[
          DrawingLayer(
            id: 'layer-visible',
            name: 'Visible',
            isVisible: true,
            isLocked: false,
            opacity: 1.0,
            order: 0,
          ),
          DrawingLayer(
            id: 'layer-hidden',
            name: 'Oculta',
            isVisible: false,
            isLocked: false,
            opacity: 1.0,
            order: 1,
          ),
        ];

        final List<Stroke> strokes = <Stroke>[
          _dotStroke(
            id: 's-visible',
            layerId: 'layer-visible',
            x: 20,
            y: 20,
            color: const Color(0xFFFF0000),
          ),
          _dotStroke(
            id: 's-hidden',
            layerId: 'layer-hidden',
            x: 60,
            y: 20,
            color: const Color(0xFF0000FF),
          ),
        ];

        final ExportResult png1x = await exporter.renderToBytes(
          layers: layers,
          strokes: strokes,
          logicalSize: const Size(80, 40),
          options: const ExportOptions(
            format: ExportFormat.png,
            scale: ExportScale.x1,
            includeBackground: false,
          ),
        );

        // PNG magic header: 0x89 0x50 0x4E 0x47
        expect(png1x.bytes.sublist(0, 4), equals(<int>[0x89, 0x50, 0x4E, 0x47]));
        expect(png1x.pixelWidth, equals(80));
        expect(png1x.pixelHeight, equals(40));

        final img.Image? decoded = img.decodePng(png1x.bytes);
        expect(decoded, isNotNull);

        // Visible red stroke pixel at (20, 20) is opaque red.
        final img.Pixel visiblePixel = decoded!.getPixel(20, 20);
        expect(visiblePixel.r, greaterThan(200));
        expect(visiblePixel.a, greaterThan(200));

        // Hidden blue stroke pixel at (60, 20) must remain completely transparent!
        final img.Pixel hiddenPixel = decoded.getPixel(60, 20);
        expect(hiddenPixel.a, equals(0));

        // 2x resolution doubles output dimensions cleanly.
        final ExportResult png2x = await exporter.renderToBytes(
          layers: layers,
          strokes: strokes,
          logicalSize: const Size(80, 40),
          options: const ExportOptions(
            format: ExportFormat.png,
            scale: ExportScale.x2,
            includeBackground: true,
          ),
        );
        expect(png2x.pixelWidth, equals(160));
        expect(png2x.pixelHeight, equals(80));
      },
    );

    test(
      'respects includeTemplates toggle and encodes valid JPG with save & share',
      () async {
        const List<DrawingLayer> layers = <DrawingLayer>[
          DrawingLayer(
            id: DrawingLayer.vectorTemplateLayerId,
            name: 'Cuadrícula',
            isVisible: true,
            isLocked: true,
            opacity: 1.0,
            order: 0,
            isTemplateLayer: true,
            template: CanvasTemplate.vector(
              CanvasTemplateType.grid,
              spacing: 16.0,
              lineColor: Color(0xFF000000),
            ),
          ),
          DrawingLayer(
            id: DrawingLayer.defaultLayerId,
            name: 'Capa 1',
            isVisible: true,
            isLocked: false,
            opacity: 1.0,
            order: 1,
          ),
        ];

        final ExportResult withTemplate = await exporter.renderToBytes(
          layers: layers,
          strokes: const <Stroke>[],
          logicalSize: const Size(64, 64),
          options: const ExportOptions(
            format: ExportFormat.png,
            includeBackground: false,
            includeTemplates: true,
          ),
        );
        final ExportResult withoutTemplate = await exporter.renderToBytes(
          layers: layers,
          strokes: const <Stroke>[],
          logicalSize: const Size(64, 64),
          options: const ExportOptions(
            format: ExportFormat.png,
            includeBackground: false,
            includeTemplates: false,
          ),
        );

        final img.Image decodedWith = img.decodePng(withTemplate.bytes)!;
        final img.Image decodedWithout = img.decodePng(withoutTemplate.bytes)!;

        // Grid line passes through x=16, y=8 -> non-transparent only when includeTemplates=true.
        expect(decodedWith.getPixel(16, 8).a, greaterThan(0));
        expect(decodedWithout.getPixel(16, 8).a, equals(0));

        // JPG export + save + share delegate.
        final File exportedJpg = await exporter.exportAndShare(
          layers: layers,
          strokes: const <Stroke>[],
          logicalSize: const Size(64, 64),
          options: const ExportOptions(
            format: ExportFormat.jpg,
            scale: ExportScale.x1,
            includeBackground: false, // JPG forces solid background.
          ),
          documentTitle: 'Prueba JPG',
        );

        expect(await exportedJpg.exists(), isTrue);
        final List<int> jpgBytes = await exportedJpg.readAsBytes();
        // JPEG SOI magic bytes: 0xFF 0xD8
        expect(jpgBytes.sublist(0, 2), equals(<int>[0xFF, 0xD8]));
        expect(fakeShare.lastFilePath, equals(exportedJpg.path));
        expect(fakeShare.lastMimeType, equals('image/jpeg'));
      },
    );
  });
}
