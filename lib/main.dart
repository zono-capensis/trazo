import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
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

/// Root widget for the Trazo collaborative drawing application.
class TrazoApp extends StatelessWidget {
  /// Creates the root [TrazoApp].
  const TrazoApp({super.key});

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
      home: const CanvasScreen(),
    );
  }
}

enum _ActivePopover { none, colorPicker, strokeSettings }

/// Fullscreen drawing screen hosting [DrawingCanvas], a compact floating
/// toolbar, and non-intrusive popovers for color and brush settings.
class CanvasScreen extends StatefulWidget {
  /// Creates a [CanvasScreen].
  const CanvasScreen({super.key, this.localAuthorId = 'local-user'});

  /// Author identifier assigned to locally drawn strokes and undo/redo stacks.
  final String localAuthorId;

  @override
  State<CanvasScreen> createState() => _CanvasScreenState();
}

class _CanvasScreenState extends State<CanvasScreen> {
  late final DrawingHistory _drawingHistory;
  late final DrawingController _drawingController;
  final ToolController _toolController = ToolController();
  final TransformationController _transformationController =
      TransformationController();

  _ActivePopover _activePopover = _ActivePopover.none;

  @override
  void initState() {
    super.initState();
    _drawingHistory = DrawingHistory(defaultAuthorId: widget.localAuthorId);
    _drawingController = DrawingController(history: _drawingHistory);
  }

  @override
  void dispose() {
    _drawingController.dispose();
    _drawingHistory.dispose();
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
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _toolController,
          _drawingHistory,
        ]),
        builder: (BuildContext context, _) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DrawingCanvas(
                controller: _drawingController,
                transformationController: _transformationController,
                authorId: widget.localAuthorId,
                brushType: _toolController.brushType,
                strokeColor: _toolController.color,
                baseWidth: _toolController.strokeWidth,
                opacity: _toolController.opacity,
                stylusOnly: _toolController.stylusOnly,
                onStrokeCompleted: _handleStrokeCompleted,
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
                          onBrushSelected: _handleBrushSelected,
                          onToggleColorPicker: () =>
                              _togglePopover(_ActivePopover.colorPicker),
                          onToggleStrokeSettings: () =>
                              _togglePopover(_ActivePopover.strokeSettings),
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
                      ],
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
