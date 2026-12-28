import 'dart:async' show Timer;
import 'dart:io' show File;

import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:image_picker/image_picker.dart'
    show ImagePicker, ImageSource, XFile;
import 'package:material_ui/material_ui.dart';

import 'canvas/canvas.dart';
import 'export/export.dart';
import 'models/models.dart';
import 'screens/timelapse_screen.dart';
import 'state/state.dart';
import 'storage/storage.dart';
import 'sync/sync.dart';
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
  const TrazoApp({
    super.key,
    this.onPickReferenceImage,
    this.syncService,
    this.canvasRepository,
    this.paletteRepository,
    this.offlineSyncQueue,
    this.canvasExporter,
    this.toolbarLayoutController,
    this.autoSaveDebounce = const Duration(seconds: 2),
    this.localAuthorId = 'local-user',
  });

  /// Optional custom gallery picker callback (defaults to `image_picker`).
  final ReferenceImagePicker? onPickReferenceImage;

  /// Optional injected [SyncService] (defaults to [WebSocketSyncService]).
  final SyncService? syncService;

  /// Optional injected [CanvasRepository] (defaults to [FileCanvasRepository]).
  final CanvasRepository? canvasRepository;

  /// Optional injected [ColorPaletteRepository] (defaults to local JSON file).
  final ColorPaletteRepository? paletteRepository;

  /// Optional injected [OfflineSyncQueue] (defaults to persistent file store).
  final OfflineSyncQueue? offlineSyncQueue;

  /// Optional injected [CanvasExporter] for offscreen PNG/JPG export.
  final CanvasExporter? canvasExporter;

  /// Optional injected [ToolbarLayoutController] for docking & Zen mode state.
  final ToolbarLayoutController? toolbarLayoutController;

  /// Quiet period before debounced auto-save persists changes to disk.
  final Duration autoSaveDebounce;

  /// Author identifier assigned to locally drawn strokes and sync messages.
  final String localAuthorId;

  static ThemeData _buildDarkTheme() {
    const ColorScheme darkScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFF60A5FA),
      onPrimary: Color(0xFF0B192E),
      primaryContainer: Color(0xFF1E3A5F),
      onPrimaryContainer: Color(0xFFDBEAFE),
      secondary: Color(0xFF94A3B8),
      onSecondary: Color(0xFF0F172A),
      secondaryContainer: Color(0xFF282D38),
      onSecondaryContainer: Color(0xFFE2E8F0),
      tertiary: Color(0xFF34D399),
      onTertiary: Color(0xFF052E16),
      error: Color(0xFFF87171),
      onError: Color(0xFF450A0A),
      errorContainer: Color(0xFF7F1D1D),
      onErrorContainer: Color(0xFFFEE2E2),
      surface: Color(0xFF181A20),
      onSurface: Color(0xFFF1F5F9),
      onSurfaceVariant: Color(0xFF9CA3AF),
      surfaceContainerLow: Color(0xFF1F222B),
      surfaceContainerHighest: Color(0xFF2B303C),
      outline: Color(0xFF4B5563),
      outlineVariant: Color(0xFF333846),
      inverseSurface: Color(0xFFF1F5F9),
      onInverseSurface: Color(0xFF111827),
      shadow: Color(0xFF000000),
      scrim: Color(0xFF000000),
    );

    return ThemeData(
      colorScheme: darkScheme,
      useMaterial3: true,
      dialogTheme: const DialogThemeData(
        backgroundColor: Color(0xFF181A20),
        surfaceTintColor: Color(0x00000000),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trazo',
      debugShowCheckedModeBanner: false,
      theme: _buildDarkTheme(),
      themeMode: ThemeMode.dark,
      home: CanvasScreen(
        localAuthorId: localAuthorId,
        onPickReferenceImage: onPickReferenceImage,
        syncService: syncService,
        canvasRepository: canvasRepository,
        paletteRepository: paletteRepository,
        offlineSyncQueue: offlineSyncQueue,
        canvasExporter: canvasExporter,
        toolbarLayoutController: toolbarLayoutController,
        autoSaveDebounce: autoSaveDebounce,
      ),
    );
  }
}

enum _ActivePopover {
  none,
  colorPicker,
  strokeSettings,
  fillSettings,
  layers,
  templates,
  symmetry,
  syncSession,
}

/// Fullscreen tablet drawing screen hosting [DrawingCanvas], layered rendering,
/// ergonomic dockable toolbar, Zen mode, multi-touch undo/redo, real-time sync,
/// local persistence, and PNG/JPG export.
class CanvasScreen extends StatefulWidget {
  /// Creates a [CanvasScreen].
  const CanvasScreen({
    super.key,
    this.localAuthorId = 'local-user',
    this.onPickReferenceImage,
    this.syncService,
    this.canvasRepository,
    this.paletteRepository,
    this.offlineSyncQueue,
    this.canvasExporter,
    this.toolbarLayoutController,
    this.autoSaveDebounce = const Duration(seconds: 2),
  });

  /// Author identifier assigned to locally drawn strokes and undo/redo stacks.
  final String localAuthorId;

  /// Optional override for picking a local reference image (useful for tests).
  final ReferenceImagePicker? onPickReferenceImage;

  /// Optional injected [SyncService] transport (defaults to WebSockets).
  final SyncService? syncService;

  /// Optional injected [CanvasRepository] (defaults to local JSON files).
  final CanvasRepository? canvasRepository;

  /// Optional injected [ColorPaletteRepository] (defaults to local JSON file).
  final ColorPaletteRepository? paletteRepository;

  /// Optional injected persistent [OfflineSyncQueue].
  final OfflineSyncQueue? offlineSyncQueue;

  /// Optional injected [CanvasExporter] for PNG/JPG export.
  final CanvasExporter? canvasExporter;

  /// Optional injected [ToolbarLayoutController] for docking & Zen mode.
  final ToolbarLayoutController? toolbarLayoutController;

  /// Quiet period before debounced auto-save persists changes.
  final Duration autoSaveDebounce;

  @override
  State<CanvasScreen> createState() => _CanvasScreenState();
}

class _CanvasScreenState extends State<CanvasScreen> {
  final GlobalKey _toolbarKey = GlobalKey();
  late final DrawingHistory _drawingHistory;
  late final DrawingController _drawingController;
  final LayerManager _layerManager = LayerManager();
  final ReferenceImageCache _referenceImageCache = ReferenceImageCache();
  final FillImageCache _fillImageCache = FillImageCache();
  final LassoSelectionController _selectionController =
      LassoSelectionController();
  final ToolController _toolController = ToolController();
  final TransformationController _transformationController =
      TransformationController();
  final ImagePicker _imagePicker = ImagePicker();

  late final CanvasRepository _repository;
  late final ColorPaletteController _paletteController;
  late final AutoSaveController _autoSaveController;
  late final CanvasExporter _exporter;
  late final bool _ownsToolbarLayout;
  late final ToolbarLayoutController _toolbarLayout;
  late final bool _ownsOfflineQueue;
  late final OfflineSyncQueue _offlineQueue;
  late final bool _ownsSyncService;
  late final SyncService _syncService;
  late final CanvasSyncCoordinator _syncCoordinator;

  late String _currentDocumentId;
  late String _currentDocumentTitle;
  late DateTime _currentDocumentCreatedAt;

  _ActivePopover _activePopover = _ActivePopover.none;
  String? _blockedNoticeMessage;
  Timer? _blockedNoticeTimer;
  Size _lastToolbarSize = const Size(320, 48);

  @override
  void initState() {
    super.initState();
    final CanvasDocument initialDoc = CanvasDocument.createEmpty(
      title: 'Lienzo 1',
    );
    _currentDocumentId = initialDoc.id;
    _currentDocumentTitle = initialDoc.title;
    _currentDocumentCreatedAt = initialDoc.createdAt;

    _drawingHistory = DrawingHistory(defaultAuthorId: widget.localAuthorId);
    _drawingController = DrawingController(history: _drawingHistory);

    _repository = widget.canvasRepository ?? FileCanvasRepository();
    _paletteController = ColorPaletteController(
      repository: widget.paletteRepository,
    );
    _autoSaveController = AutoSaveController(
      repository: _repository,
      snapshotBuilder: _buildDocumentSnapshot,
      debounceDuration: widget.autoSaveDebounce,
    );
    _exporter = widget.canvasExporter ?? CanvasExporter();

    _ownsToolbarLayout = widget.toolbarLayoutController == null;
    _toolbarLayout =
        widget.toolbarLayoutController ?? ToolbarLayoutController();

    _ownsOfflineQueue = widget.offlineSyncQueue == null;
    _offlineQueue =
        widget.offlineSyncQueue ??
        OfflineSyncQueue(store: FileOfflineQueueStore());

    _ownsSyncService = widget.syncService == null;
    _syncService =
        widget.syncService ??
        WebSocketSyncService(localAuthorId: widget.localAuthorId);

    _syncCoordinator = CanvasSyncCoordinator(
      syncService: _syncService,
      drawingController: _drawingController,
      layerManager: _layerManager,
      offlineQueue: _offlineQueue,
      localDisplayName: 'Tablet',
      localCursorColor: _toolController.color,
    );

    _initializePersistence();
    _paletteController.load();
  }

  Future<void> _initializePersistence() async {
    try {
      await _offlineQueue.load();
      final List<CanvasDocumentSummary> existing = await _repository
          .listDocuments();
      if (!mounted) {
        return;
      }
      if (existing.isNotEmpty &&
          !_autoSaveController.hasPendingChanges &&
          !_drawingHistory.hasStrokes) {
        final CanvasDocument? latest = await _repository.loadDocument(
          existing.first.id,
        );
        if (latest != null && mounted && !_drawingHistory.hasStrokes) {
          _applyLoadedDocument(latest);
        }
      } else if (existing.isEmpty) {
        await _repository.saveDocument(_buildDocumentSnapshot());
      }
    } catch (_) {
      // Storage bootstrap should never crash the drawing surface.
    }
  }

  CanvasDocument _buildDocumentSnapshot() {
    return CanvasDocument(
      id: _currentDocumentId,
      title: _currentDocumentTitle,
      createdAt: _currentDocumentCreatedAt,
      updatedAt: DateTime.now().toUtc(),
      layers: _layerManager.layers,
      strokes: _drawingHistory.strokes,
      fills: _drawingHistory.fills,
    );
  }

  void _applyLoadedDocument(CanvasDocument document) {
    _selectionController.clearSelection();
    _autoSaveController.markClean();
    _currentDocumentId = document.id;
    _currentDocumentTitle = document.title;
    _currentDocumentCreatedAt = document.createdAt;
    _layerManager.loadLayers(document.layers);
    _drawingHistory.replaceAllStrokes(document.strokes, fills: document.fills);
    _transformationController.value = Matrix4.identity();

    for (final DrawingLayer layer in document.layers) {
      final String? refPath = layer.template?.imagePath;
      if (refPath != null && refPath.isNotEmpty) {
        _referenceImageCache.preload(refPath);
      }
    }
  }

  @override
  void dispose() {
    _blockedNoticeTimer?.cancel();
    _autoSaveController.dispose();
    if (_ownsToolbarLayout) {
      _toolbarLayout.dispose();
    }
    _syncCoordinator.dispose();
    if (_ownsOfflineQueue) {
      _offlineQueue.dispose();
    }
    if (_ownsSyncService) {
      _syncService.dispose();
    }
    _drawingController.dispose();
    _drawingHistory.dispose();
    _layerManager.dispose();
    _referenceImageCache.dispose();
    _fillImageCache.dispose();
    _selectionController.dispose();
    _paletteController.dispose();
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

  void _handleToggleZenMode() {
    _closePopovers();
    _toolbarLayout.toggleZenMode();
  }

  void _handleBrushSelected(BrushType brush) {
    _selectionController.clearSelection();
    if (!_toolController.fillToolActive &&
        !_toolController.lassoToolActive &&
        !_toolController.eyedropperActive &&
        _toolController.brushType == brush) {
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

  void _handleToggleFillTool() {
    _selectionController.clearSelection();
    if (_toolController.fillToolActive) {
      _togglePopover(_ActivePopover.fillSettings);
      return;
    }
    _toolController.setFillToolActive(true);
    _closePopovers();
  }

  void _handleToggleLassoTool() {
    _closePopovers();
    if (_toolController.lassoToolActive) {
      _selectionController.clearSelection();
      _toolController.setLassoToolActive(false);
    } else {
      _toolController.setLassoToolActive(true);
    }
  }

  void _handleConfirmSelection() {
    if (!_selectionController.hasSelection) {
      return;
    }
    if (!_selectionController.transform.isIdentity) {
      final List<Stroke> transformed =
          _selectionController.buildTransformedStrokes();
      final StrokeBatchOperation op = StrokeBatchOperation(
        id: StrokeBatchOperation.generateId(),
        authorId: widget.localAuthorId,
        kind: StrokeBatchKind.transform,
        beforeStrokes: _selectionController.selectedStrokes,
        afterStrokes: transformed,
        transform: _selectionController.transform,
        timestamp: DateTime.now().microsecondsSinceEpoch,
      );
      _drawingController.applyStrokeBatch(op);
      _syncCoordinator.notifyLocalStrokeBatch(op);
      _autoSaveController.scheduleSave();
    }
    _selectionController.clearSelection();
  }

  void _handleDuplicateSelection() {
    if (!_selectionController.hasSelection) {
      return;
    }
    final List<Stroke> duplicated = _selectionController.buildDuplicatedStrokes(
      authorId: widget.localAuthorId,
    );
    if (duplicated.isEmpty) {
      return;
    }
    final StrokeBatchOperation op = StrokeBatchOperation(
      id: StrokeBatchOperation.generateId(),
      authorId: widget.localAuthorId,
      kind: StrokeBatchKind.duplicate,
      afterStrokes: duplicated,
      transform: _selectionController.transform,
      timestamp: DateTime.now().microsecondsSinceEpoch,
    );
    _drawingController.applyStrokeBatch(op);
    _syncCoordinator.notifyLocalStrokeBatch(op);
    _autoSaveController.scheduleSave();
    _selectionController.selectStrokes(duplicated);
  }

  void _handleDeleteSelection() {
    if (!_selectionController.hasSelection) {
      return;
    }
    final StrokeBatchOperation op = StrokeBatchOperation(
      id: StrokeBatchOperation.generateId(),
      authorId: widget.localAuthorId,
      kind: StrokeBatchKind.delete,
      beforeStrokes: _selectionController.selectedStrokes,
      timestamp: DateTime.now().microsecondsSinceEpoch,
    );
    _drawingController.applyStrokeBatch(op);
    _syncCoordinator.notifyLocalStrokeBatch(op);
    _autoSaveController.scheduleSave();
    _selectionController.clearSelection();
  }

  void _handleCancelSelection() {
    _selectionController.clearSelection();
  }

  void _handleFillCompleted(FillOperation fill) {
    _toolController.recordUsedColor(fill.color);
    _syncCoordinator.notifyLocalFill(fill);
    _autoSaveController.scheduleSave();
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
    _syncCoordinator.notifyLocalStrokeEnd(stroke);
    _autoSaveController.scheduleSave();
  }

  void _handleLocalUndo() {
    _selectionController.clearSelection();
    final HistoryOperationOutcome? undone = _drawingController.undoOperation();
    if (undone != null) {
      _syncCoordinator.notifyLocalUndo(
        authorId: widget.localAuthorId,
        strokeId: undone.id,
      );
      _autoSaveController.scheduleSave();
    }
  }

  void _handleLocalRedo() {
    _selectionController.clearSelection();
    final HistoryOperationOutcome? redone = _drawingController.redoOperation();
    if (redone != null) {
      _syncCoordinator.notifyLocalRedo(
        authorId: widget.localAuthorId,
        strokeId: redone.id,
      );
      _autoSaveController.scheduleSave();
    }
  }

  void _showStatusNotice(String message) {
    _blockedNoticeTimer?.cancel();
    setState(() {
      _blockedNoticeMessage = message;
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

  void _handleDrawBlocked(LayerDrawBlockReason reason) {
    _showStatusNotice(reason.message);
  }

  void _handleQuickShapeSnapped(QuickShapeType type) {
    _showStatusNotice('QuickShape: ${type.label}');
  }

  void _handleEyedropperColorPicked(Color sampled) {
    _toolController.selectColor(
      sampled,
      addToRecent: true,
      switchFromEraser: true,
    );
    _toolController.setEyedropperActive(false);
    _syncCoordinator.setLocalCursorColor(sampled);
    _showStatusNotice('Color: #${ColorPickerPanel.formatHex(sampled)}');
  }

  void _handleToggleEyedropper() {
    _closePopovers();
    _selectionController.clearSelection();
    _toolController.toggleEyedropper();
  }

  void _resetViewport() {
    _transformationController.value = Matrix4.identity();
  }

  void _handleDeleteLayer(String layerId) {
    if (_layerManager.deleteLayer(layerId)) {
      _selectionController.clearSelection();
      _drawingController.removeStrokesForLayer(layerId);
      _syncCoordinator.notifyLocalLayerUpdate(
        action: LayerUpdateAction.delete,
        layerId: layerId,
      );
      _autoSaveController.scheduleSave();
    }
  }

  void _handleDuplicateLayer(String layerId) {
    final DrawingLayer? copy = _layerManager.duplicateLayer(
      layerId,
      requesterAuthorId: widget.localAuthorId,
    );
    if (copy == null) {
      return;
    }
    _selectionController.clearSelection();
    final StrokeBatchOperation? strokeBatch = _drawingController
        .duplicateStrokesForLayer(
          sourceLayerId: layerId,
          targetLayerId: copy.id,
          authorId: widget.localAuthorId,
        );
    _syncCoordinator.notifyLocalLayerUpdate(
      action: LayerUpdateAction.reorder,
      layers: _layerManager.layers,
    );
    if (strokeBatch != null) {
      _syncCoordinator.notifyLocalStrokeBatch(strokeBatch);
    }
    _autoSaveController.scheduleSave();
    _showStatusNotice('Capa duplicada: ${copy.name}');
  }

  Future<void> _handleShareCurrentCanvasInRoom(String? customServerUrl) async {
    await _autoSaveController.flushNow();
    final SyncSessionInfo info = await _syncService.createRoom(
      serverUrl: customServerUrl,
    );
    if (!mounted) {
      return;
    }
    if (info.isConnected) {
      _syncCoordinator.broadcastFullState();
      if (info.roomCode != null) {
        _showStatusNotice('Sala ${info.roomCode} lista para compartir');
      }
    }
  }

  Future<void> _handleShareProjectInRoom(String documentId) async {
    await _openProjectById(documentId);
    if (!mounted) {
      return;
    }
    if (_syncService.sessionInfo.isConnected) {
      _syncCoordinator.broadcastFullState();
    } else {
      await _handleShareCurrentCanvasInRoom(null);
    }
    if (mounted) {
      setState(() {
        _activePopover = _ActivePopover.syncSession;
      });
    }
  }

  void _handleLocalLayerChanged(
    LayerUpdateAction action, {
    DrawingLayer? layer,
    String? layerId,
    List<DrawingLayer>? layers,
  }) {
    _syncCoordinator.notifyLocalLayerUpdate(
      action: action,
      layer: layer,
      layerId: layerId,
      layers: layers,
    );
    _autoSaveController.scheduleSave();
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
    final DrawingLayer created = _layerManager.addReferenceImageLayer(
      imagePath: pickedPath,
      name: fileName.isNotEmpty ? 'Ref: $fileName' : 'Imagen de referencia',
      opacity: 0.5,
    );
    _syncCoordinator.notifyLocalLayerUpdate(
      action: LayerUpdateAction.create,
      layer: created,
    );
    _autoSaveController.scheduleSave();
    await _referenceImageCache.preload(pickedPath);
  }

  Future<void> _openProjectsGallery() async {
    _closePopovers();
    await _autoSaveController.flushNow();
    try {
      await _repository.saveDocument(_buildDocumentSnapshot());
    } catch (_) {
      // Continue opening gallery cleanly even if initial save is unavailable.
    }
    if (!mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return ProjectsGalleryDialog(
          repository: _repository,
          activeDocumentId: _currentDocumentId,
          onCreateNew: _createNewProject,
          onOpenDocument: _openProjectById,
          onDocumentRenamed: (String id, String newTitle) {
            if (id == _currentDocumentId) {
              setState(() {
                _currentDocumentTitle = newTitle;
              });
            }
          },
          onDocumentDeleted: _handleProjectDeleted,
          onShareDocumentInRoom: _handleShareProjectInRoom,
        );
      },
    );
  }

  Future<void> _openExportDialog() async {
    _closePopovers();
    final Size viewportSize = MediaQuery.sizeOf(context);

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return ExportDialog(
          logicalSize: viewportSize,
          activeLayerName: _layerManager.activeLayer.name,
          onSave: (ExportOptions options) async {
            final ExportResult result = await _exporter.renderToBytes(
              layers: _layerManager.layers,
              strokes: _drawingHistory.strokes,
              fills: _drawingHistory.fills,
              logicalSize: viewportSize,
              options: options,
              documentTitle: _currentDocumentTitle,
              activeLayerId: _layerManager.activeLayerId,
              referenceImageCache: _referenceImageCache,
              fillImageCache: _fillImageCache,
            );
            final File saved = await _exporter.saveExportToFile(result);
            return 'Guardado: ${saved.path.split('/').last}';
          },
          onShare: (ExportOptions options) async {
            await _exporter.exportAndShare(
              layers: _layerManager.layers,
              strokes: _drawingHistory.strokes,
              fills: _drawingHistory.fills,
              logicalSize: viewportSize,
              options: options,
              documentTitle: _currentDocumentTitle,
              activeLayerId: _layerManager.activeLayerId,
              referenceImageCache: _referenceImageCache,
              fillImageCache: _fillImageCache,
            );
          },
        );
      },
    );
  }

  Future<void> _openTimelapsePlayer() async {
    _closePopovers();
    _selectionController.clearSelection();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => TimelapseScreen(
          layers: _layerManager.layers,
          strokes: _drawingHistory.strokes,
          title: _currentDocumentTitle,
        ),
      ),
    );
  }

  Future<void> _createNewProject() async {
    await _autoSaveController.flushNow();
    final List<CanvasDocumentSummary> existing = await _repository
        .listDocuments();
    final CanvasDocument created = CanvasDocument.createEmpty(
      title: 'Lienzo ${existing.length + 1}',
    );
    await _repository.saveDocument(created);
    if (!mounted) {
      return;
    }
    setState(() {
      _applyLoadedDocument(created);
    });
  }

  Future<void> _openProjectById(String documentId) async {
    if (documentId == _currentDocumentId) {
      return;
    }
    await _autoSaveController.flushNow();
    final CanvasDocument? loaded = await _repository.loadDocument(documentId);
    if (loaded == null || !mounted) {
      return;
    }
    setState(() {
      _applyLoadedDocument(loaded);
    });
  }

  Future<void> _handleProjectDeleted(String deletedId) async {
    if (deletedId != _currentDocumentId) {
      return;
    }
    final List<CanvasDocumentSummary> remaining = await _repository
        .listDocuments();
    if (!mounted) {
      return;
    }
    if (remaining.isNotEmpty) {
      final CanvasDocument? next = await _repository.loadDocument(
        remaining.first.id,
      );
      if (next != null && mounted) {
        setState(() {
          _applyLoadedDocument(next);
        });
        return;
      }
    }
    final CanvasDocument fresh = CanvasDocument.createEmpty(title: 'Lienzo 1');
    await _repository.saveDocument(fresh);
    if (mounted) {
      setState(() {
        _applyLoadedDocument(fresh);
      });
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
      _selectionController.clearSelection();
      _drawingController.clear();
      _syncCoordinator.broadcastFullState();
      _autoSaveController.scheduleSave();
    }
  }

  void _handleToolbarDragStart(DragStartDetails details) {
    _closePopovers();
    final RenderBox? box =
        _toolbarKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _lastToolbarSize = box.size;
      final Offset topLeft = box.localToGlobal(Offset.zero);
      _toolbarLayout.beginDrag(topLeft);
    } else {
      _toolbarLayout.beginDrag(details.globalPosition);
    }
  }

  void _handleToolbarDragUpdate(DragUpdateDetails details) {
    final Size viewport = MediaQuery.sizeOf(context);
    _toolbarLayout.updateDrag(
      details.delta,
      viewport,
      toolbarSize: _lastToolbarSize,
    );
  }

  void _handleToolbarDragEnd(DragEndDetails details) {
    final Size viewport = MediaQuery.sizeOf(context);
    final Offset center = Offset(
      _toolbarLayout.floatingOffset.dx + (_lastToolbarSize.width * 0.5),
      _toolbarLayout.floatingOffset.dy + (_lastToolbarSize.height * 0.5),
    );
    _toolbarLayout.finishDrag(center, viewport);
  }

  Widget? _buildActivePopoverWidget() {
    return switch (_activePopover) {
      _ActivePopover.none => null,
      _ActivePopover.colorPicker => ColorPickerPanel(
        selectedColor: _toolController.color,
        recentColors: _toolController.recentColors,
        savedPalettes: _paletteController.palettes,
        onColorChanged: (Color color) {
          _toolController.selectColor(color, switchFromEraser: true);
          _syncCoordinator.setLocalCursorColor(color);
        },
        onColorCommitted: (Color color) {
          _toolController.selectColor(
            color,
            addToRecent: true,
            switchFromEraser: true,
          );
          _syncCoordinator.setLocalCursorColor(color);
        },
        onCreatePalette: (String name) {
          _paletteController.createPalette(
            name,
            initialColors: <Color>[_toolController.color],
          );
        },
        onAddColorToPalette: (String paletteId, Color color) {
          _paletteController.addColorToPalette(paletteId, color);
        },
        onRemoveColorFromPalette: (String paletteId, Color color) {
          _paletteController.removeColorFromPalette(paletteId, color);
        },
        onDeletePalette: (String paletteId) {
          _paletteController.deletePalette(paletteId);
        },
      ),
      _ActivePopover.strokeSettings => StrokeSettingsPanel(
        brushType: _toolController.brushType,
        color: _toolController.color,
        strokeWidth: _toolController.strokeWidth,
        opacity: _toolController.opacity,
        stabilization: _toolController.stabilization,
        quickShapeEnabled: _toolController.quickShapeEnabled,
        onStrokeWidthChanged: _toolController.setStrokeWidth,
        onOpacityChanged: _toolController.setOpacity,
        onStabilizationChanged: _toolController.setStabilization,
        onQuickShapeChanged: _toolController.setQuickShapeEnabled,
      ),
      _ActivePopover.fillSettings => FillSettingsPanel(
        tolerance: _toolController.fillTolerance,
        onToleranceChanged: _toolController.setFillTolerance,
      ),
      _ActivePopover.layers => LayersPanel(
        layerManager: _layerManager,
        localAuthorId: widget.localAuthorId,
        onDeleteLayer: _handleDeleteLayer,
        onDuplicateLayer: _handleDuplicateLayer,
        onLocalLayerChanged: _handleLocalLayerChanged,
      ),
      _ActivePopover.templates => TemplatesPanel(
        layerManager: _layerManager,
        onImportReferenceImage: _handleImportReferenceImage,
        onLocalLayerChanged: _handleLocalLayerChanged,
      ),
      _ActivePopover.symmetry => SymmetryPanel(
        symmetryMode: _toolController.symmetryMode,
        radialAxes: _toolController.radialAxes,
        onSymmetryModeChanged: _toolController.setSymmetryMode,
        onRadialAxesChanged: _toolController.setRadialAxes,
      ),
      _ActivePopover.syncSession => SyncSessionPanel(
        sessionInfo: _syncCoordinator.sessionInfo,
        displayName: _syncCoordinator.localDisplayName,
        currentDocumentTitle: _currentDocumentTitle,
        currentStrokeCount: _drawingHistory.strokes.length,
        onDisplayNameChanged: _syncCoordinator.setLocalDisplayName,
        onShareCurrentCanvas: _handleShareCurrentCanvasInRoom,
        onCreateRoom: (String? customUrl) async {
          await _syncService.createRoom(serverUrl: customUrl);
        },
        onJoinRoom: (String roomCode, String serverUrl) async {
          await _syncService.joinRoom(roomCode: roomCode, serverUrl: serverUrl);
        },
        onDisconnect: _syncService.disconnect,
      ),
    };
  }

  Widget _buildToolbarChrome(BuildContext context) {
    final bool isVertical = _toolbarLayout.isVertical;
    final Widget toolbar = KeyedSubtree(
      key: _toolbarKey,
      child: FloatingToolbar(
        selectedBrush: _toolController.brushType,
        selectedColor: _toolController.color,
        strokeWidth: _toolController.strokeWidth,
        opacity: _toolController.opacity,
        stylusOnly: _toolController.stylusOnly,
        canUndo: _drawingHistory.canUndo,
        canRedo: _drawingHistory.canRedo,
        hasStrokes: _drawingHistory.hasStrokes,
        isColorPickerOpen: _activePopover == _ActivePopover.colorPicker,
        isStrokeSettingsOpen: _activePopover == _ActivePopover.strokeSettings,
        isLayersPanelOpen: _activePopover == _ActivePopover.layers,
        isTemplatesPanelOpen: _activePopover == _ActivePopover.templates,
        isSymmetryPanelOpen: _activePopover == _ActivePopover.symmetry,
        isSyncPanelOpen: _activePopover == _ActivePopover.syncSession,
        isEyedropperActive: _toolController.eyedropperActive,
        isFillToolActive: _toolController.fillToolActive,
        isLassoToolActive: _toolController.lassoToolActive,
        symmetryMode: _toolController.symmetryMode,
        syncSessionInfo: _syncCoordinator.sessionInfo,
        axis: isVertical ? Axis.vertical : Axis.horizontal,
        onOpenProjectsGallery: _openProjectsGallery,
        onOpenExportDialog: _openExportDialog,
        onOpenTimelapse: _openTimelapsePlayer,
        onToggleZenMode: _handleToggleZenMode,
        onDragStart: _handleToolbarDragStart,
        onDragUpdate: _handleToolbarDragUpdate,
        onDragEnd: _handleToolbarDragEnd,
        onBrushSelected: _handleBrushSelected,
        onToggleFillTool: _handleToggleFillTool,
        onToggleLassoTool: _handleToggleLassoTool,
        onToggleColorPicker: () => _togglePopover(_ActivePopover.colorPicker),
        onToggleEyedropper: _handleToggleEyedropper,
        onToggleStrokeSettings: () =>
            _togglePopover(_ActivePopover.strokeSettings),
        onToggleLayersPanel: () => _togglePopover(_ActivePopover.layers),
        onToggleTemplatesPanel: () => _togglePopover(_ActivePopover.templates),
        onToggleSymmetryPanel: () => _togglePopover(_ActivePopover.symmetry),
        onToggleSyncPanel: () => _togglePopover(_ActivePopover.syncSession),
        onUndo: _handleLocalUndo,
        onRedo: _handleLocalRedo,
        onClearCanvas: _confirmClearCanvas,
        onToggleStylusOnly: _toolController.toggleStylusOnly,
      ),
    );

    final Widget? popover = _buildActivePopoverWidget();

    if (_toolbarLayout.isDragging ||
        _toolbarLayout.dockEdge == ToolbarDockEdge.floating) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned(
            left: _toolbarLayout.floatingOffset.dx,
            top: _toolbarLayout.floatingOffset.dy,
            child: toolbar,
          ),
          if (popover != null && !_toolbarLayout.isDragging)
            SafeArea(
              child: Align(
                alignment: Alignment.center,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: popover,
                ),
              ),
            ),
        ],
      );
    }

    switch (_toolbarLayout.dockEdge) {
      case ToolbarDockEdge.top:
        return SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 12, left: 12, right: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  toolbar,
                  if (popover != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: popover,
                    ),
                ],
              ),
            ),
          ),
        );

      case ToolbarDockEdge.bottom:
        return SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12, left: 12, right: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (popover != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: popover,
                    ),
                  toolbar,
                ],
              ),
            ),
          ),
        );

      case ToolbarDockEdge.left:
        return SafeArea(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 12, top: 12, bottom: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  toolbar,
                  if (popover != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: popover,
                    ),
                ],
              ),
            ),
          ),
        );

      case ToolbarDockEdge.right:
        return SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12, top: 12, bottom: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  if (popover != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: popover,
                    ),
                  toolbar,
                ],
              ),
            ),
          ),
        );

      case ToolbarDockEdge.floating:
        return const SizedBox.shrink();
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
          _paletteController,
          _drawingHistory,
          _layerManager,
          _selectionController,
          _syncCoordinator,
          _autoSaveController,
          _toolbarLayout,
        ]),
        builder: (BuildContext context, _) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DrawingCanvas(
                controller: _drawingController,
                transformationController: _transformationController,
                layerManager: _layerManager,
                selectionController: _selectionController,
                referenceImageCache: _referenceImageCache,
                fillImageCache: _fillImageCache,
                authorId: widget.localAuthorId,
                brushType: _toolController.brushType,
                strokeColor: _toolController.color,
                baseWidth: _toolController.strokeWidth,
                opacity: _toolController.opacity,
                stabilization: _toolController.stabilization,
                quickShapeEnabled: _toolController.quickShapeEnabled,
                eyedropperActive: _toolController.eyedropperActive,
                fillToolActive: _toolController.fillToolActive,
                lassoToolActive: _toolController.lassoToolActive,
                fillTolerance: _toolController.fillTolerance,
                symmetryMode: _toolController.symmetryMode,
                radialAxes: _toolController.radialAxes,
                stylusOnly: _toolController.stylusOnly,
                onStrokeStarted: _syncCoordinator.notifyLocalStrokeStart,
                onStrokePointAppended: _syncCoordinator.notifyLocalStrokePoint,
                onStrokeCompleted: _handleStrokeCompleted,
                onStrokeCancelled: _syncCoordinator.notifyLocalStrokeCancelled,
                onFillCompleted: _handleFillCompleted,
                onQuickShapeSnapped: _handleQuickShapeSnapped,
                onColorPicked: _handleEyedropperColorPicked,
                onTwoFingerTapUndo: _handleLocalUndo,
                onThreeFingerTapRedo: _handleLocalRedo,
                onCursorMoved: (Offset scenePos, bool isDrawing) {
                  _syncCoordinator.notifyLocalCursor(
                    scenePosition: scenePos,
                    isDrawing: isDrawing,
                    color: _toolController.color,
                  );
                },
                onDrawBlocked: _handleDrawBlocked,
              ),

              // Live remote participant cursors overlay
              RemoteCursorsOverlay(
                coordinator: _syncCoordinator,
                transformationController: _transformationController,
              ),

              // Transparent barrier to dismiss open popovers without smudging
              if (!_toolbarLayout.isZenMode &&
                  _activePopover != _ActivePopover.none)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _closePopovers,
                    child: const SizedBox.expand(),
                  ),
                ),

              // Zen mode restore pill vs full ergonomic dockable toolbar
              if (_toolbarLayout.isZenMode)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Tooltip(
                        message: 'Salir de pantalla limpia',
                        child: Material(
                          color: colors.surface.withValues(alpha: 0.78),
                          elevation: 3,
                          shape: const StadiumBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const Key('exit_zen_mode_button'),
                            onTap: _handleToggleZenMode,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.fullscreen_exit,
                                    size: 16,
                                    color: colors.onSurface,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Mostrar barra',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: colors.onSurface,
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
                )
              else
                _buildToolbarChrome(context),

              // Discreet viewport rotation & zoom reset pill (visible when rotated or zoomed)
              ListenableBuilder(
                listenable: _transformationController,
                builder: (BuildContext context, _) {
                  final Matrix4 m = _transformationController.value;
                  final double scale = ViewportMath.extractScale(m);
                  final double degrees = ViewportMath.extractRotationDegrees(m);
                  final bool isTransformed =
                      degrees.abs() >= 1.0 || (scale - 1.0).abs() >= 0.03;
                  if (!isTransformed) {
                    return const SizedBox.shrink();
                  }

                  final int roundedDeg = degrees.round();
                  final int roundedZoom = (scale * 100).round();

                  return SafeArea(
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Tooltip(
                          message: 'Restablecer vista (0° / 100%)',
                          child: Material(
                            color: colors.surface.withValues(alpha: 0.90),
                            elevation: 4,
                            shape: StadiumBorder(
                              side: BorderSide(color: colors.outlineVariant),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const Key('reset_viewport_button'),
                              onTap: _resetViewport,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.restart_alt,
                                      size: 15,
                                      color: colors.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '$roundedDeg° · $roundedZoom%',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onSurface,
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
                  );
                },
              ),

              // Selection transform action bar (Confirmar, Duplicar, Eliminar, Cancelar)
              if (_selectionController.hasSelection)
                SafeArea(
                  child: Align(
                    alignment: _toolbarLayout.dockEdge == ToolbarDockEdge.bottom
                        ? Alignment.topCenter
                        : Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: SelectionActionBar(
                        selectedCount:
                            _selectionController.selectedStrokes.length,
                        transform: _selectionController.transform,
                        onConfirm: _handleConfirmSelection,
                        onFlipHorizontal:
                            _selectionController.toggleFlipHorizontal,
                        onFlipVertical: _selectionController.toggleFlipVertical,
                        onDuplicate: _handleDuplicateSelection,
                        onDelete: _handleDeleteSelection,
                        onCancel: _handleCancelSelection,
                      ),
                    ),
                  ),
                ),

              // Subtle visual notice (locked layer, QuickShape snap, or eyedropper pick)
              if (_blockedNoticeMessage != null)
                SafeArea(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: IgnorePointer(
                        child: Material(
                          key: const Key('layer_blocked_banner'),
                          color: colors.surface.withValues(alpha: 0.94),
                          elevation: 4,
                          shape: StadiumBorder(
                            side: BorderSide(color: colors.outlineVariant),
                          ),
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
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _blockedNoticeMessage!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: colors.onSurface,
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
