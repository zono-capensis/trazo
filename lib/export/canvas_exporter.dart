import 'dart:io' show Directory, File;
import 'dart:typed_data' show ByteData, Uint8List;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart'
    show getApplicationDocumentsDirectory;
import 'package:share_plus/share_plus.dart'
    show ShareParams, SharePlus, XFile;

import '../canvas/fill_image_cache.dart';
import '../canvas/reference_image_cache.dart';
import '../canvas/stroke_painter.dart';
import '../canvas/template_renderer.dart';
import '../models/canvas_template.dart';
import '../models/drawing_layer.dart';
import '../models/fill_operation.dart';
import '../models/layer_blend_mode.dart';
import '../models/stroke.dart';
import 'export_options.dart';

/// Result of an offscreen canvas render containing encoded image bytes and
/// metadata ready to be saved or shared.
@immutable
class ExportResult {
  /// Creates an [ExportResult].
  const ExportResult({
    required this.bytes,
    required this.pixelWidth,
    required this.pixelHeight,
    required this.format,
    required this.suggestedFileName,
  });

  /// Encoded PNG or JPG bytes.
  final Uint8List bytes;

  /// Rendered image width in physical pixels.
  final int pixelWidth;

  /// Rendered image height in physical pixels.
  final int pixelHeight;

  /// Image format of [bytes].
  final ExportFormat format;

  /// Sanitized file name including extension (e.g. `boceto_2x.png`).
  final String suggestedFileName;
}

/// Abstraction for invoking the native OS share sheet so UI and export logic
/// stay decoupled and unit-testable.
abstract class ExportShareDelegate {
  /// Shares the exported image file at [filePath].
  Future<void> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
  });
}

/// Default [ExportShareDelegate] backed by `share_plus`.
class SharePlusExportDelegate implements ExportShareDelegate {
  /// Creates a [SharePlusExportDelegate].
  const SharePlusExportDelegate();

  @override
  Future<void> shareFile({
    required String filePath,
    required String mimeType,
    String? subject,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(filePath, mimeType: mimeType)],
        subject: subject,
      ),
    );
  }
}

/// Callback supplying the directory where exported images are saved.
typedef ExportDirectoryProvider = Future<Directory> Function();

/// Decoupled offscreen rendering and file export service for Trazo canvases.
///
/// Renders visible [DrawingLayer]s in z-order with per-layer opacity, isolated
/// layer erasing, optional vector/image templates, and optional transparent or
/// solid background into PNG or JPG bytes.
class CanvasExporter {
  /// Creates a [CanvasExporter].
  CanvasExporter({
    this.strokeRenderer = const StrokeRenderer(),
    this.templateRenderer = const TemplateRenderer(),
    ExportDirectoryProvider? directoryProvider,
    ExportShareDelegate? shareDelegate,
  }) : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider,
       _shareDelegate = shareDelegate ?? const SharePlusExportDelegate();

  /// Renderer used for all freehand strokes.
  final StrokeRenderer strokeRenderer;

  /// Renderer used for procedural vector templates and reference images.
  final TemplateRenderer templateRenderer;

  final ExportDirectoryProvider _directoryProvider;
  final ExportShareDelegate _shareDelegate;

  static Future<Directory> _defaultDirectoryProvider() async {
    final Directory appDocs = await getApplicationDocumentsDirectory();
    return Directory('${appDocs.path}/trazo_exports');
  }

  /// Builds a filesystem-safe export filename from [documentTitle] and [options].
  static String buildFileName({
    required String documentTitle,
    required ExportOptions options,
    DateTime? timestamp,
  }) {
    final String slug = documentTitle
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final String base = slug.isEmpty ? 'trazo' : slug;
    final DateTime time = (timestamp ?? DateTime.now()).toUtc();
    final String stamp =
        '${time.year}'
        '${time.month.toString().padLeft(2, '0')}'
        '${time.day.toString().padLeft(2, '0')}_'
        '${time.hour.toString().padLeft(2, '0')}'
        '${time.minute.toString().padLeft(2, '0')}'
        '${time.second.toString().padLeft(2, '0')}';
    return '${base}_${options.scale.label}_$stamp.${options.format.extension}';
  }

  /// Renders the canvas offscreen to encoded PNG or JPG bytes.
  Future<ExportResult> renderToBytes({
    required List<DrawingLayer> layers,
    required List<Stroke> strokes,
    List<FillOperation> fills = const <FillOperation>[],
    required ui.Size logicalSize,
    required ExportOptions options,
    String documentTitle = 'trazo',
    ReferenceImageCache? referenceImageCache,
    FillImageCache? fillImageCache,
  }) async {
    final double safeWidth = logicalSize.width > 0 ? logicalSize.width : 1280.0;
    final double safeHeight = logicalSize.height > 0 ? logicalSize.height : 800.0;
    final ui.Size clampedLogical = ui.Size(safeWidth, safeHeight);
    final double scaleFactor = options.scale.factor;
    final int pixelWidth = (safeWidth * scaleFactor).round().clamp(1, 8192);
    final int pixelHeight = (safeHeight * scaleFactor).round().clamp(1, 8192);

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Rect logicalRect = ui.Offset.zero & clampedLogical;
    final ui.Canvas canvas = ui.Canvas(
      recorder,
      ui.Rect.fromLTWH(0, 0, pixelWidth.toDouble(), pixelHeight.toDouble()),
    );

    canvas.scale(scaleFactor, scaleFactor);

    // Optional solid background fill (always enabled for JPG).
    if (options.effectiveIncludeBackground) {
      canvas.drawRect(
        logicalRect,
        ui.Paint()..color = options.backgroundColor,
      );
    }

    // Group strokes by layerId in O(N).
    final Map<String, List<Stroke>> strokesByLayer = <String, List<Stroke>>{};
    for (final Stroke stroke in strokes) {
      strokesByLayer
          .putIfAbsent(stroke.layerId, () => <Stroke>[])
          .add(stroke);
    }

    final Map<String, List<FillOperation>> fillsByLayer =
        <String, List<FillOperation>>{};
    for (final FillOperation fill in fills) {
      fillsByLayer
          .putIfAbsent(fill.layerId, () => <FillOperation>[])
          .add(fill);
    }

    // Sort layers strictly bottom-to-top by `order`.
    final List<DrawingLayer> orderedLayers = List<DrawingLayer>.from(layers)
      ..sort((DrawingLayer a, DrawingLayer b) => a.order.compareTo(b.order));

    for (final DrawingLayer layer in orderedLayers) {
      if (!layer.isVisible || layer.opacity <= 0.0) {
        continue;
      }

      if (layer.isTemplateLayer) {
        if (!options.includeTemplates) {
          continue;
        }
        final CanvasTemplate? template = layer.template;
        if (template == null || template.type == CanvasTemplateType.blank) {
          continue;
        }
        final ui.Image? refImage =
            (template.isReferenceImage && template.imagePath != null)
            ? referenceImageCache?.getImage(template.imagePath!)
            : null;
        if (template.isReferenceImage && refImage == null) {
          continue;
        }

        templateRenderer.paintTemplate(
          canvas: canvas,
          visibleSceneRect: logicalRect,
          viewportSize: clampedLogical,
          template: template,
          viewportScale: 1.0,
          opacity: layer.opacity,
          referenceImage: refImage,
        );
        continue;
      }

      final List<Stroke> layerStrokes =
          strokesByLayer[layer.id] ?? const <Stroke>[];
      final List<FillOperation> layerFills =
          fillsByLayer[layer.id] ?? const <FillOperation>[];
      if (layerStrokes.isEmpty && layerFills.isEmpty) {
        continue;
      }

      final bool hasEraser = layerStrokes.any((Stroke s) => s.isEraser);
      final bool hasAlphaLock = layerStrokes.any((Stroke s) => s.clipToAlpha);
      final bool hasBlend = layer.blendMode != LayerBlendMode.normal;
      final bool needsSaveLayer = hasEraser || hasAlphaLock || hasBlend;

      if (needsSaveLayer) {
        canvas.saveLayer(
          logicalRect,
          ui.Paint()
            ..blendMode = layer.blendMode.flutterBlendMode
            ..color = ui.Color.fromRGBO(0, 0, 0, layer.opacity),
        );
      }

      final double strokeLayerOpacity = needsSaveLayer ? 1.0 : layer.opacity;
      for (final FillOperation fill in layerFills) {
        final CachedFillLayer? cached = fillImageCache?.get(fill.id);
        if (cached != null) {
          canvas.drawImageRect(
            cached.image,
            ui.Rect.fromLTWH(
              0,
              0,
              cached.image.width.toDouble(),
              cached.image.height.toDouble(),
            ),
            cached.sceneRect,
            ui.Paint()
              ..color = ui.Color.fromRGBO(
                0,
                0,
                0,
                (fill.opacity * strokeLayerOpacity).clamp(0.0, 1.0),
              )
              ..filterQuality = ui.FilterQuality.medium,
          );
        }
      }
      for (final Stroke stroke in layerStrokes) {
        strokeRenderer.paintStroke(
          canvas,
          stroke,
          layerOpacity: strokeLayerOpacity,
        );
      }

      if (needsSaveLayer) {
        canvas.restore();
      }
    }

    final ui.Picture picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(pixelWidth, pixelHeight);
      final Uint8List encodedBytes = await _encodeImage(
        image: image,
        options: options,
      );
      return ExportResult(
        bytes: encodedBytes,
        pixelWidth: pixelWidth,
        pixelHeight: pixelHeight,
        format: options.format,
        suggestedFileName: buildFileName(
          documentTitle: documentTitle,
          options: options,
        ),
      );
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }

  /// Writes [result] to the device's exports directory and returns the [File].
  Future<File> saveExportToFile(ExportResult result) async {
    final Directory dir = await _directoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final File target = File('${dir.path}/${result.suggestedFileName}');
    await target.writeAsBytes(result.bytes, flush: true);
    return target;
  }

  /// Renders, saves, and opens the native OS share sheet for the exported file.
  Future<File> exportAndShare({
    required List<DrawingLayer> layers,
    required List<Stroke> strokes,
    List<FillOperation> fills = const <FillOperation>[],
    required ui.Size logicalSize,
    required ExportOptions options,
    String documentTitle = 'trazo',
    ReferenceImageCache? referenceImageCache,
    FillImageCache? fillImageCache,
  }) async {
    final ExportResult result = await renderToBytes(
      layers: layers,
      strokes: strokes,
      fills: fills,
      logicalSize: logicalSize,
      options: options,
      documentTitle: documentTitle,
      referenceImageCache: referenceImageCache,
      fillImageCache: fillImageCache,
    );
    final File file = await saveExportToFile(result);
    await _shareDelegate.shareFile(
      filePath: file.path,
      mimeType: options.format.mimeType,
      subject: documentTitle,
    );
    return file;
  }

  Future<Uint8List> _encodeImage({
    required ui.Image image,
    required ExportOptions options,
  }) async {
    if (options.format == ExportFormat.png) {
      final ByteData? pngData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (pngData == null) {
        throw StateError('Failed to encode exported canvas to PNG.');
      }
      return pngData.buffer.asUint8List();
    }

    // JPEG encoding from raw RGBA pixel buffer via `package:image`.
    final ByteData? rgbaData = await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    if (rgbaData == null) {
      throw StateError('Failed to extract RGBA pixels for JPEG export.');
    }

    final img.Image decoded = img.Image.fromBytes(
      width: image.width,
      height: image.height,
      bytes: rgbaData.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    return Uint8List.fromList(
      img.encodeJpg(decoded, quality: options.jpgQuality),
    );
  }
}
