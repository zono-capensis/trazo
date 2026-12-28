import 'dart:convert' show jsonDecode, jsonEncode, utf8;
import 'dart:io' show Directory;
import 'dart:ui' show Color, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/canvas.dart';
import 'package:trazo/export/export.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/state.dart';
import 'package:trazo/storage/storage.dart';

Stroke _stroke({
  required String id,
  required String layerId,
  required int timestamp,
  BrushType brushType = BrushType.pen,
  Color color = const Color(0xFF2563EB),
  double baseWidth = 4.0,
  double opacity = 0.9,
  bool isEraser = false,
  List<StrokePoint>? points,
}) {
  return Stroke(
    id: id,
    layerId: layerId,
    authorId: 'tablet-a',
    color: color,
    baseWidth: baseWidth,
    brushType: brushType,
    isEraser: isEraser,
    opacity: opacity,
    timestamp: timestamp,
    points:
        points ??
        <StrokePoint>[
          StrokePoint(x: 10, y: 20, pressure: 0.6, tilt: 0, timestamp: timestamp),
          StrokePoint(
            x: 50,
            y: 40,
            pressure: 0.7,
            tilt: 0,
            timestamp: timestamp + 10,
          ),
          StrokePoint(
            x: 90,
            y: 30,
            pressure: 0.8,
            tilt: 0,
            timestamp: timestamp + 20,
          ),
        ],
  );
}

void main() {
  group('BrushType.airbrush & ColorPalette JSON serialization + persistence', () {
    test('serializes and deserializes airbrush brushType cleanly', () {
      expect(BrushType.airbrush.toJson(), equals('airbrush'));
      expect(BrushType.fromJson('airbrush'), equals(BrushType.airbrush));

      final Stroke airbrushStroke = _stroke(
        id: 'air-1',
        layerId: DrawingLayer.defaultLayerId,
        timestamp: 5000,
        brushType: BrushType.airbrush,
        baseWidth: 24.0,
        opacity: 0.45,
      );

      final Map<String, dynamic> decoded =
          jsonDecode(jsonEncode(airbrushStroke.toJson()))
              as Map<String, dynamic>;
      expect(decoded['brushType'], equals('airbrush'));
      expect(Stroke.fromJson(decoded), equals(airbrushStroke));

      const PressureNormalizer normalizer = PressureNormalizer();
      final double lightWidth = normalizer.resolveStrokeWidth(
        baseWidth: 24.0,
        pressure: 0.2,
        brushType: BrushType.airbrush,
      );
      final double heavyWidth = normalizer.resolveStrokeWidth(
        baseWidth: 24.0,
        pressure: 0.9,
        brushType: BrushType.airbrush,
      );
      expect(heavyWidth, greaterThan(lightWidth));
    });

    test('ColorPalette round-trips hex strings and integer ARGB entries', () {
      final ColorPalette palette = ColorPalette(
        id: 'pal-1',
        name: 'Tonos cálidos',
        colors: const <int>[0xFFDC2626, 0xFFEA580C, 0xFFF59E0B],
      );

      final Map<String, dynamic> encoded =
          jsonDecode(jsonEncode(palette.toJson())) as Map<String, dynamic>;
      expect(
        encoded['colors'],
        equals(<String>['#DC2626', '#EA580C', '#F59E0B']),
      );
      expect(ColorPalette.fromJson(encoded), equals(palette));

      // Also accepts raw integer ARGB entries.
      final ColorPalette fromInts = ColorPalette.fromJson(<String, dynamic>{
        'id': 'pal-int',
        'name': 'Numérica',
        'colors': <int>[0xFF16A34A, 0xFF2563EB],
      });
      expect(fromInts.colors, equals(<int>[0xFF16A34A, 0xFF2563EB]));
    });

    test('ColorPaletteController persists palettes to local JSON file across reloads', () async {
      final Directory tempDir = await Directory.systemTemp.createTemp(
        'trazo_palettes_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final FileColorPaletteRepository repo = FileColorPaletteRepository(
        directoryProvider: () async => tempDir,
      );
      final ColorPaletteController ctrl1 = ColorPaletteController(
        repository: repo,
      );
      addTearDown(ctrl1.dispose);

      await ctrl1.load();
      final ColorPalette? created = await ctrl1.createPalette(
        'Retrato',
        initialColors: const <Color>[Color(0xFFDC2626)],
      );
      expect(created, isNotNull);

      await ctrl1.addColorToPalette(created!.id, const Color(0xFF2563EB));
      // Duplicate color is ignored cleanly.
      expect(
        await ctrl1.addColorToPalette(created.id, const Color(0xFF2563EB)),
        isFalse,
      );

      // Reload into a brand-new controller -> palettes & colors persist!
      final ColorPaletteController ctrl2 = ColorPaletteController(
        repository: FileColorPaletteRepository(
          directoryProvider: () async => tempDir,
        ),
      );
      addTearDown(ctrl2.dispose);
      await ctrl2.load();

      expect(ctrl2.palettes, hasLength(1));
      expect(ctrl2.palettes.first.name, equals('Retrato'));
      expect(
        ctrl2.palettes.first.colors,
        equals(<int>[0xFFDC2626, 0xFF2563EB]),
      );

      // Remove a color and delete palette.
      await ctrl2.removeColorFromPalette(created.id, const Color(0xFFDC2626));
      expect(ctrl2.palettes.first.colors, equals(<int>[0xFF2563EB]));

      await ctrl2.deletePalette(created.id);
      expect(ctrl2.palettes, isEmpty);
    });
  });

  group('CanvasExporter SVG & active-layer export', () {
    final List<DrawingLayer> layers = const <DrawingLayer>[
      DrawingLayer(
        id: 'layer-1',
        name: 'Boceto',
        isVisible: true,
        opacity: 0.8,
        order: 0,
      ),
      DrawingLayer(
        id: 'layer-2',
        name: 'Tinta & Color',
        isVisible: true,
        opacity: 1.0,
        order: 1,
      ),
      DrawingLayer(
        id: 'layer-hidden',
        name: 'Oculta',
        isVisible: false,
        opacity: 1.0,
        order: 2,
      ),
    ];

    final List<Stroke> strokes = <Stroke>[
      _stroke(
        id: 's-1',
        layerId: 'layer-1',
        timestamp: 100,
        color: const Color(0xFFDC2626),
      ),
      _stroke(
        id: 's-air',
        layerId: 'layer-2',
        timestamp: 200,
        brushType: BrushType.airbrush,
        color: const Color(0xFF16A34A),
      ),
      _stroke(
        id: 's-dot',
        layerId: 'layer-2',
        timestamp: 250,
        points: const <StrokePoint>[
          StrokePoint(x: 45, y: 55, pressure: 0.5, tilt: 0, timestamp: 250),
        ],
      ),
      _stroke(
        id: 's-hidden',
        layerId: 'layer-hidden',
        timestamp: 300,
        color: const Color(0xFF000000),
      ),
    ];

    test('generates valid SVG with <svg>, <g> layers, and <path>/<circle> vectors', () async {
      final CanvasExporter exporter = CanvasExporter();
      final ExportResult result = await exporter.renderToBytes(
        layers: layers,
        strokes: strokes,
        logicalSize: const Size(800, 600),
        options: const ExportOptions(
          format: ExportFormat.svg,
          includeBackground: true,
        ),
        documentTitle: 'Mi Dibujo',
      );

      expect(result.format, equals(ExportFormat.svg));
      expect(result.suggestedFileName, endsWith('.svg'));

      final String svg = utf8.decode(result.bytes);
      expect(svg, contains('<svg xmlns="http://www.w3.org/2000/svg"'));
      expect(svg, contains('viewBox="0 0 800.00 600.00"'));
      expect(svg, contains('<rect width="100%" height="100%"'));
      expect(svg, contains('<g id="layer-1" data-name="Boceto" opacity="0.80">'));
      expect(svg, contains('<g id="layer-2" data-name="Tinta &amp; Color">'));
      expect(svg, isNot(contains('layer-hidden')));
      expect(svg, contains('<path d="M 10.00 20.00'));
      expect(svg, contains('stroke="#DC2626"'));
      expect(svg, contains('stroke="#16A34A"'));
      expect(svg, contains('<circle cx="45.00" cy="55.00"'));
      expect(svg, contains('</svg>'));
    });

    test('exports only the active layer when ExportLayerScope.activeLayerOnly is selected', () {
      final CanvasExporter exporter = CanvasExporter();
      final String svg = exporter.renderToSvg(
        layers: layers,
        strokes: strokes,
        logicalSize: const Size(800, 600),
        options: const ExportOptions(
          format: ExportFormat.svg,
          layerScope: ExportLayerScope.activeLayerOnly,
          includeBackground: false,
        ),
        activeLayerId: 'layer-1',
      );

      expect(svg, isNot(contains('<rect ')));
      expect(svg, contains('id="layer-1"'));
      expect(svg, isNot(contains('id="layer-2"')));
      expect(svg, contains('stroke="#DC2626"'));
      expect(svg, isNot(contains('stroke="#16A34A"')));
    });
  });

  group('TimelapseTimeline chronological ordering & progress slicing', () {
    test('orders strokes chronologically by timestamp, skips hidden layers, and slices by progress', () {
      final List<DrawingLayer> layers = const <DrawingLayer>[
        DrawingLayer(id: 'visible', name: 'Visible', isVisible: true, order: 0),
        DrawingLayer(id: 'hidden', name: 'Oculta', isVisible: false, order: 1),
      ];

      final Stroke lateStroke = _stroke(
        id: 's-late',
        layerId: 'visible',
        timestamp: 3000,
      );
      final Stroke earlyStroke = _stroke(
        id: 's-early',
        layerId: 'visible',
        timestamp: 1000,
      );
      final Stroke midStroke = _stroke(
        id: 's-mid',
        layerId: 'visible',
        timestamp: 2000,
        points: const <StrokePoint>[
          StrokePoint(x: 0, y: 0, pressure: 0.5, tilt: 0, timestamp: 2000),
          StrokePoint(x: 10, y: 0, pressure: 0.5, tilt: 0, timestamp: 2001),
          StrokePoint(x: 20, y: 0, pressure: 0.5, tilt: 0, timestamp: 2002),
          StrokePoint(x: 30, y: 0, pressure: 0.5, tilt: 0, timestamp: 2003),
        ],
      );
      final Stroke hiddenStroke = _stroke(
        id: 's-hidden',
        layerId: 'hidden',
        timestamp: 1500,
      );

      final TimelapseTimeline timeline = TimelapseTimeline.fromCanvas(
        strokes: <Stroke>[lateStroke, hiddenStroke, earlyStroke, midStroke],
        layers: layers,
      );

      // Strictly chronological and excluding hidden layer.
      expect(timeline.totalStrokes, equals(3));
      expect(
        timeline.orderedStrokes.map<String>((Stroke s) => s.id),
        equals(<String>['s-early', 's-mid', 's-late']),
      );

      // 0% progress -> empty.
      expect(timeline.strokesAtProgress(0.0), isEmpty);
      expect(timeline.visibleStrokeCountAt(0.0), equals(0));

      // 50% progress across 3 strokes -> exactPosition = 1.5 -> 1 full + 50% of midStroke (2/4 pts).
      final List<Stroke> halfway = timeline.strokesAtProgress(0.5);
      expect(halfway, hasLength(2));
      expect(halfway[0].id, equals('s-early'));
      expect(halfway[1].id, equals('s-mid'));
      expect(halfway[1].points, hasLength(2));
      expect(timeline.visibleStrokeCountAt(0.5), equals(2));

      // 100% progress -> all 3 complete strokes.
      final List<Stroke> complete = timeline.strokesAtProgress(1.0);
      expect(complete, hasLength(3));
      expect(complete[1].points, hasLength(4));
      expect(timeline.visibleStrokeCountAt(1.0), equals(3));
    });
  });
}
