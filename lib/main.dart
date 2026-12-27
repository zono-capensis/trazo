import 'dart:async' show Timer;

import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:image_picker/image_picker.dart'
    show ImagePicker, ImageSource, XFile;
import 'package:material_ui/material_ui.dart';

import 'canvas/canvas.dart';
import 'models/models.dart';
import 'state/state.dart';
import 'widgets/widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const TrazoApp());
}

/// Callback signature for picking a local reference image file path.
typedef ReferenceImagePicker = Future<String?> Function();

/// Root widget for the Trazo collaborative drawing application.
class TrazoApp extends StatelessWidget {
  /// Creates the root [TrazoApp].
  const TrazoApp({super.key, this.onPickReferenceImage});

  /// Optional custom gallery picker callback (defaults to `image_picker`).
  final ReferenceImagePicker? onPickReferenceImage;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trazo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F2937),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: CanvasScreen(onPickReferenceImage: onPickReferenceImage),
    );
  }
}

enum _ActivePopover { none, colorPicker, strokeSettings, layers, templates }

/// Fullscreen drawing screen hosting [DrawingCanvas], layered rendering,
/// templates, a compact floating toolbar, and non-intrusive popovers.
class CanvasScreen extends StatefulWidget {
  /// Creates a [CanvasScreen].
  const CanvasScreen({
    super.key,
    this.localAuthorId = 'local-user',
    this.onPickReferenceImage,
  });

  /// Author identifier assigned to locally drawn strokes and undo/redo stacks.
  final String localAuthorId;

  /// Optional override for picking a local reference image (useful for tests).
  final ReferenceImagePicker? onPickReferenceImage;

  @override
  State<CanvasScreen> createState() => _CanvasScreenState();
}

class _CanvasScreenState extends State<CanvasScreen> {
  late final DrawingHistory _drawingHistory;
  late final DrawingController _drawingController;
  final LayerManager _layerManager = LayerManager();
  final ReferenceImageCache _referenceImageCache = ReferenceImageCache();
  final ToolController _toolController = ToolController();
  final TransformationController _transformationController =
      TransformationController();
  final ImagePicker _imagePicker = ImagePicker();

  _ActivePopover _activePopover = _ActivePopover.none;
  String? _blockedNoticeMessage;
  Timer? _blockedNoticeTimer;

  @override
  void initState() {
    super.initState();
    _drawingHistory = DrawingHistory(defaultAuthorId: widget.localAuthorId);
    _drawingController = DrawingController(history: _drawingHistory);
  }

  @override
  void dispose() {
    _blockedNoticeTimer?.cancel();
    _drawingController.dispose();
    _drawingHistory.dispose();
    _layerManager.dispose();
    _referenceImageCache.dispose();
    _toolController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  void _closePopovers() {
    if (_activePopover == _ActivePopover.none) {
      return;
    }
    setState(() {
      _activePopover = _ActivePopover.none;
    });
  }

  void _handleBrushSelected(BrushType brush) {
    if (_toolController.brushType == brush) {
      setState(() {
        _activePopover = _activePopover == _ActivePopover.strokeSettings
            ? _ActivePopover.none
            : _ActivePopover.strokeSettings;
      });
      return;
    }
    _toolController.selectBrush(brush);
    _closePopovers();
  }

  void _togglePopover(_ActivePopover target) {
    setState(() {
      _activePopover = _activePopover == target ? _ActivePopover.none : target;
    });
  }

  void _handleStrokeCompleted(Stroke stroke) {
    if (!stroke.isEraser) {
      _toolController.recordUsedColor(stroke.color);
    }
  }

  void _handleDrawBlocked(LayerDrawBlockReason reason) {
    _blockedNoticeTimer?.cancel();
    setState(() {
      _blockedNoticeMessage = reason.message;
    });
    _blockedNoticeTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!mounted) {
        return;
      }
      setState(() {
        _blockedNoticeMessage = null;
      });
    });
  }

  void _handleDeleteLayer(String layerId) {
    if (_layerManager.deleteLayer(layerId)) {
      _drawingController.removeStrokesForLayer(layerId);
    }
  }

  Future<void> _handleImportReferenceImage() async {
    String? pickedPath;
    if (widget.onPickReferenceImage != null) {
      pickedPath = await widget.onPickReferenceImage!();
    } else {
      final XFile? picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
      );
      pickedPath = picked?.path;
    }

    if (!mounted || pickedPath == null || pickedPath.isEmpty) {
      return;
    }

    final String fileName = pickedPath.split('/').last;
    _layerManager.addReferenceImageLayer(
      imagePath: pickedPath,
      name: fileName.isNotEmpty ? 'Ref: $fileName' : 'Imagen de referencia',
      opacity: 0.5,
    );
    await _referenceImageCache.preload(pickedPath);
  }

  Future<void> _confirmClearCanvas() async {
    _closePopovers();
    if (!_drawingHistory.hasStrokes) {
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Limpiar lienzo'),
          content: const Text(
            '¿Seguro que quieres borrar todos los trazos del lienzo?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('confirm_clear_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Limpiar'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      _drawingController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _toolController,
          _drawingHistory,
          _layerManager,
        ]),
        builder: (BuildContext context, _) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DrawingCanvas(
                controller: _drawingController,
                transformationController: _transformationController,
                layerManager: _layerManager,
                referenceImageCache: _referenceImageCache,
                authorId: widget.localAuthorId,
                brushType: _toolController.brushType,
                strokeColor: _toolController.color,
                baseWidth: _toolController.strokeWidth,
                opacity: _toolController.opacity,
                stylusOnly: _toolController.stylusOnly,
                onStrokeCompleted: _handleStrokeCompleted,
                onDrawBlocked: _handleDrawBlocked,
              ),

              // Transparent barrier to dismiss open popovers without smudging
              if (_activePopover != _ActivePopover.none)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _closePopovers,
                    child: const SizedBox.expand(),
                  ),
                ),

              // Floating toolbar + anchored popovers
              SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: 12,
                      left: 12,
                      right: 12,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        FloatingToolbar(
                          selectedBrush: _toolController.brushType,
                          selectedColor: _toolController.color,
                          strokeWidth: _toolController.strokeWidth,
                          opacity: _toolController.opacity,
                          stylusOnly: _toolController.stylusOnly,
                          canUndo: _drawingHistory.canUndo,
                          canRedo: _drawingHistory.canRedo,
                          hasStrokes: _drawingHistory.hasStrokes,
                          isColorPickerOpen:
                              _activePopover == _ActivePopover.colorPicker,
                          isStrokeSettingsOpen:
                              _activePopover == _ActivePopover.strokeSettings,
                          isLayersPanelOpen:
                              _activePopover == _ActivePopover.layers,
                          isTemplatesPanelOpen:
                              _activePopover == _ActivePopover.templates,
                          onBrushSelected: _handleBrushSelected,
                          onToggleColorPicker: () =>
                              _togglePopover(_ActivePopover.colorPicker),
                          onToggleStrokeSettings: () =>
                              _togglePopover(_ActivePopover.strokeSettings),
                          onToggleLayersPanel: () =>
                              _togglePopover(_ActivePopover.layers),
                          onToggleTemplatesPanel: () =>
                              _togglePopover(_ActivePopover.templates),
                          onUndo: _drawingController.undo,
                          onRedo: _drawingController.redo,
                          onClearCanvas: _confirmClearCanvas,
                          onToggleStylusOnly: _toolController.toggleStylusOnly,
                        ),
                        if (_activePopover == _ActivePopover.colorPicker)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: ColorPickerPanel(
                              selectedColor: _toolController.color,
                              recentColors: _toolController.recentColors,
                              onColorChanged: (Color color) {
                                _toolController.selectColor(
                                  color,
                                  switchFromEraser: true,
                                );
                              },
                              onColorCommitted: (Color color) {
                                _toolController.selectColor(
                                  color,
                                  addToRecent: true,
                                  switchFromEraser: true,
                                );
                              },
                            ),
                          ),
                        if (_activePopover == _ActivePopover.strokeSettings)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: StrokeSettingsPanel(
                              brushType: _toolController.brushType,
                              color: _toolController.color,
                              strokeWidth: _toolController.strokeWidth,
                              opacity: _toolController.opacity,
                              onStrokeWidthChanged:
                                  _toolController.setStrokeWidth,
                              onOpacityChanged: _toolController.setOpacity,
                            ),
                          ),
                        if (_activePopover == _ActivePopover.layers)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: LayersPanel(
                              layerManager: _layerManager,
                              onDeleteLayer: _handleDeleteLayer,
                            ),
                          ),
                        if (_activePopover == _ActivePopover.templates)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: TemplatesPanel(
                              layerManager: _layerManager,
                              onImportReferenceImage:
                                  _handleImportReferenceImage,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // Subtle visual notice when attempting to draw on a locked/hidden layer
              if (_blockedNoticeMessage != null)
                SafeArea(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: IgnorePointer(
                        child: Material(
                          key: const Key('layer_blocked_banner'),
                          color: colors.inverseSurface.withValues(alpha: 0.92),
                          elevation: 4,
                          shape: const StadiumBorder(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.lock_outline,
                                  size: 15,
                                  color: colors.onInverseSurface,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _blockedNoticeMessage!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: colors.onInverseSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
