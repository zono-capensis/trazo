import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/canvas_template.dart';
import '../models/drawing_layer.dart';
import '../models/layer_blend_mode.dart';

/// Reason why drawing/erasing is currently blocked on the active layer.
enum LayerDrawBlockReason {
  /// The active layer is hidden (`isVisible == false`).
  hidden,

  /// The active layer is locked (`isLocked == true`).
  locked,

  /// The active layer is a template/reference layer (`isTemplateLayer == true`).
  template,

  /// The active layer is a personal layer owned by another collaborator.
  personalLayer;

  /// Subtle Spanish feedback message for the user.
  String get message {
    return switch (this) {
      LayerDrawBlockReason.hidden =>
        'Capa oculta: actívala para dibujar o borrar.',
      LayerDrawBlockReason.locked =>
        'Capa bloqueada: desbloquéala para dibujar o borrar.',
      LayerDrawBlockReason.template =>
        'Capa de plantilla: selecciona una capa de dibujo.',
      LayerDrawBlockReason.personalLayer =>
        'Capa personal de otro usuario: solo su dueño puede editarla.',
    };
  }
}

/// Manages the ordered stack of [DrawingLayer]s, active layer selection,
/// visibility, locking, opacity, reordering, and vector/reference templates.
class LayerManager extends ChangeNotifier {
  /// Creates a [LayerManager].
  ///
  /// Initializes with a single editable default layer (`Capa 1`) when
  /// [initialLayers] is omitted or empty.
  LayerManager({
    List<DrawingLayer>? initialLayers,
    String? initialActiveLayerId,
  }) : _layers = <DrawingLayer>[],
       _nextLayerCounter = 2 {
    if (initialLayers != null && initialLayers.isNotEmpty) {
      final List<DrawingLayer> sorted = List<DrawingLayer>.from(initialLayers)
        ..sort((DrawingLayer a, DrawingLayer b) => a.order.compareTo(b.order));
      _layers.addAll(sorted);
      _normalizeOrders();
      _nextLayerCounter =
          _layers.where((DrawingLayer l) => !l.isTemplateLayer).length + 1;
      _activeLayerId =
          (initialActiveLayerId != null &&
              _layers.any((DrawingLayer l) => l.id == initialActiveLayerId))
          ? initialActiveLayerId
          : _pickFallbackActiveLayerId();
    } else {
      const DrawingLayer initial = DrawingLayer(
        id: DrawingLayer.defaultLayerId,
        name: 'Capa 1',
        isVisible: true,
        isLocked: false,
        opacity: 1.0,
        order: 0,
        isTemplateLayer: false,
      );
      _layers.add(initial);
      _activeLayerId = initial.id;
    }
  }

  final List<DrawingLayer> _layers;
  late String _activeLayerId;
  int _nextLayerCounter;

  /// Layers ordered bottom-to-top by [DrawingLayer.order] (`0` is bottom).
  List<DrawingLayer> get layers => List<DrawingLayer>.unmodifiable(_layers);

  /// Layers ordered top-to-bottom for layer panel UI presentation.
  List<DrawingLayer> get layersTopToBottom =>
      List<DrawingLayer>.unmodifiable(_layers.reversed);

  /// Identifier of the currently selected layer.
  String get activeLayerId => _activeLayerId;

  /// Currently selected [DrawingLayer].
  DrawingLayer get activeLayer {
    return getById(_activeLayerId) ?? _layers.last;
  }

  /// Whether freehand drawing or erasing is allowed on [activeLayer] (without
  /// checking author-specific ownership).
  bool get canDrawOnActiveLayer => activeLayer.canDraw;

  /// Explains why drawing is blocked on [activeLayer], or `null` if allowed.
  LayerDrawBlockReason? get activeLayerBlockReason =>
      blockReasonForAuthor(null);

  /// Explains why [authorId] is blocked from editing [layerId] (defaults to
  /// [activeLayer]), or `null` when editing is permitted.
  LayerDrawBlockReason? blockReasonForAuthor(
    String? authorId, {
    String? layerId,
  }) {
    final DrawingLayer layer = layerId != null
        ? (getById(layerId) ?? activeLayer)
        : activeLayer;
    if (!layer.isVisible) {
      return LayerDrawBlockReason.hidden;
    }
    if (layer.isLocked) {
      return LayerDrawBlockReason.locked;
    }
    if (layer.isTemplateLayer) {
      return LayerDrawBlockReason.template;
    }
    if (layer.isPersonal && (authorId == null || layer.ownerId != authorId)) {
      return LayerDrawBlockReason.personalLayer;
    }
    return null;
  }

  /// Whether [authorId] is permitted to edit [layerId] (defaults to
  /// [activeLayer]).
  bool canAuthorEditLayer(String? authorId, {String? layerId}) =>
      blockReasonForAuthor(authorId, layerId: layerId) == null;

  /// Number of regular (non-template) drawing layers currently in the stack.
  int get drawingLayerCount =>
      _layers.where((DrawingLayer l) => !l.isTemplateLayer).length;

  /// Returns the layer with [layerId], or `null` if not found.
  DrawingLayer? getById(String layerId) {
    for (final DrawingLayer layer in _layers) {
      if (layer.id == layerId) {
        return layer;
      }
    }
    return null;
  }

  /// Whether [layerId] is allowed to be deleted.
  ///
  /// Template layers can always be deleted; regular drawing layers can be
  /// deleted as long as at least one regular drawing layer remains.
  bool canDeleteLayer(String layerId) {
    final DrawingLayer? target = getById(layerId);
    if (target == null) {
      return false;
    }
    if (target.isTemplateLayer) {
      return true;
    }
    return drawingLayerCount > 1;
  }

  /// Creates a new editable drawing layer on top of the stack.
  DrawingLayer createLayer({
    String? name,
    bool select = true,
    String? ownerId,
    bool isShared = true,
  }) {
    final String layerName = name ?? 'Capa $_nextLayerCounter';
    _nextLayerCounter++;
    final DrawingLayer created = DrawingLayer(
      id: DrawingLayer.generateId(),
      name: layerName,
      isVisible: true,
      isLocked: false,
      opacity: 1.0,
      order: _layers.length,
      isTemplateLayer: false,
      ownerId: isShared ? null : ownerId,
      isShared: isShared,
    );
    _layers.add(created);
    if (select) {
      _activeLayerId = created.id;
    }
    notifyListeners();
    return created;
  }

  /// Duplicates [layerId], creating a copy with a fresh UUID and name
  /// `'<original> (copia)'` inserted immediately above the original layer in
  /// z-order without mutating the original layer.
  DrawingLayer? duplicateLayer(
    String layerId, {
    String? requesterAuthorId,
    bool select = true,
  }) {
    final int sourceIndex = _layers.indexWhere(
      (DrawingLayer l) => l.id == layerId,
    );
    if (sourceIndex < 0) {
      return null;
    }
    final DrawingLayer source = _layers[sourceIndex];
    final bool keepPersonal =
        source.isPersonal &&
        (requesterAuthorId == null || source.ownerId == requesterAuthorId);

    final DrawingLayer copy = source.copyWith(
      id: DrawingLayer.generateId(),
      name: '${source.name} (copia)',
      order: sourceIndex + 1,
      isShared: keepPersonal ? false : true,
      ownerId: keepPersonal ? source.ownerId : null,
      clearOwnerId: !keepPersonal,
    );

    _layers.insert(sourceIndex + 1, copy);
    _normalizeOrders();
    if (select && !copy.isTemplateLayer) {
      _activeLayerId = copy.id;
    }
    notifyListeners();
    return getById(copy.id);
  }

  /// Sets whether [layerId] is shared (`isShared == true`) or personal to
  /// [requesterAuthorId] (`isShared == false`).
  ///
  /// Returns `false` if [layerId] is not found, is a template layer, or is
  /// currently a personal layer owned by another collaborator.
  bool setLayerSharing(
    String layerId, {
    required bool isShared,
    required String requesterAuthorId,
  }) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0) {
      return false;
    }
    final DrawingLayer current = _layers[index];
    if (current.isTemplateLayer) {
      return false;
    }
    if (current.isPersonal && current.ownerId != requesterAuthorId) {
      return false;
    }

    final DrawingLayer updated = isShared
        ? current.copyWith(isShared: true, clearOwnerId: true)
        : current.copyWith(isShared: false, ownerId: requesterAuthorId);
    if (updated == current) {
      return true;
    }
    _layers[index] = updated;
    notifyListeners();
    return true;
  }

  /// Toggles [layerId] between shared (`Compartida`) and personal
  /// (`Solo mía`) for [requesterAuthorId].
  bool toggleLayerSharing(
    String layerId, {
    required String requesterAuthorId,
  }) {
    final DrawingLayer? current = getById(layerId);
    if (current == null) {
      return false;
    }
    return setLayerSharing(
      layerId,
      isShared: current.isPersonal,
      requesterAuthorId: requesterAuthorId,
    );
  }

  /// Deletes the layer identified by [layerId].
  ///
  /// Returns `true` if deleted, or `false` if not found or if it is the last
  /// remaining non-template drawing layer.
  bool deleteLayer(String layerId) {
    if (!canDeleteLayer(layerId)) {
      return false;
    }
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0) {
      return false;
    }
    _layers.removeAt(index);
    _normalizeOrders();

    if (_activeLayerId == layerId) {
      _activeLayerId = _pickFallbackActiveLayerId();
    }
    notifyListeners();
    return true;
  }

  /// Sets [layerId] as the currently active layer if it exists.
  void selectLayer(String layerId) {
    if (_activeLayerId == layerId || getById(layerId) == null) {
      return;
    }
    _activeLayerId = layerId;
    notifyListeners();
  }

  /// Toggles visibility of [layerId].
  void toggleVisibility(String layerId) {
    final DrawingLayer? target = getById(layerId);
    if (target == null) {
      return;
    }
    setVisibility(layerId, !target.isVisible);
  }

  /// Sets visibility of [layerId].
  void setVisibility(String layerId, bool isVisible) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 || _layers[index].isVisible == isVisible) {
      return;
    }
    _layers[index] = _layers[index].copyWith(isVisible: isVisible);
    notifyListeners();
  }

  /// Toggles lock state of [layerId].
  void toggleLock(String layerId) {
    final DrawingLayer? target = getById(layerId);
    if (target == null) {
      return;
    }
    setLock(layerId, !target.isLocked);
  }

  /// Sets lock state of [layerId].
  void setLock(String layerId, bool isLocked) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 || _layers[index].isLocked == isLocked) {
      return;
    }
    _layers[index] = _layers[index].copyWith(isLocked: isLocked);
    notifyListeners();
  }

  /// Toggles alpha lock (`alphaLock`) on [layerId].
  void toggleAlphaLock(String layerId) {
    final DrawingLayer? target = getById(layerId);
    if (target == null || target.isTemplateLayer) {
      return;
    }
    setAlphaLock(layerId, !target.alphaLock);
  }

  /// Sets alpha lock (`alphaLock`) on [layerId].
  void setAlphaLock(String layerId, bool alphaLock) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 ||
        _layers[index].isTemplateLayer ||
        _layers[index].alphaLock == alphaLock) {
      return;
    }
    _layers[index] = _layers[index].copyWith(alphaLock: alphaLock);
    notifyListeners();
  }

  /// Sets compositing [blendMode] on [layerId].
  void setBlendMode(String layerId, LayerBlendMode blendMode) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 || _layers[index].blendMode == blendMode) {
      return;
    }
    _layers[index] = _layers[index].copyWith(blendMode: blendMode);
    notifyListeners();
  }

  /// Sets opacity (`0.0..1.0`) of [layerId].
  void setOpacity(String layerId, double opacity) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0) {
      return;
    }
    final double clamped = opacity.clamp(0.0, 1.0);
    if (_layers[index].opacity == clamped) {
      return;
    }
    _layers[index] = _layers[index].copyWith(opacity: clamped);
    notifyListeners();
  }

  /// Renames [layerId] to [name].
  void renameLayer(String layerId, String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 || _layers[index].name == trimmed) {
      return;
    }
    _layers[index] = _layers[index].copyWith(name: trimmed);
    notifyListeners();
  }

  /// Reorders a layer using bottom-to-top indices (`0` = bottom).
  void reorderLayer(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _layers.length ||
        newIndex < 0 ||
        newIndex >= _layers.length ||
        oldIndex == newIndex) {
      return;
    }
    final DrawingLayer moved = _layers.removeAt(oldIndex);
    _layers.insert(newIndex, moved);
    _normalizeOrders();
    notifyListeners();
  }

  /// Reorders a layer using `ReorderableListView.onReorderItem` semantics on
  /// the top-to-bottom list (`layersTopToBottom`), where [newTopIndex] is the
  /// final target index (`0..length - 1`).
  void reorderTopToBottom(int oldTopIndex, int newTopIndex) {
    final int count = _layers.length;
    if (oldTopIndex < 0 ||
        oldTopIndex >= count ||
        newTopIndex < 0 ||
        newTopIndex >= count ||
        oldTopIndex == newTopIndex) {
      return;
    }
    final int oldBottomIndex = (count - 1) - oldTopIndex;
    final int newBottomIndex = (count - 1) - newTopIndex;
    reorderLayer(oldBottomIndex, newBottomIndex);
  }

  /// Moves [layerId] one position higher in the z-order.
  void moveLayerUp(String layerId) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 || index >= _layers.length - 1) {
      return;
    }
    reorderLayer(index, index + 1);
  }

  /// Moves [layerId] one position lower in the z-order.
  void moveLayerDown(String layerId) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index <= 0) {
      return;
    }
    reorderLayer(index, index - 1);
  }

  /// Returns the procedural vector template layer if present.
  DrawingLayer? get vectorTemplateLayer =>
      getById(DrawingLayer.vectorTemplateLayerId);

  /// Currently selected procedural vector template type (`blank` when none).
  CanvasTemplateType get activeVectorTemplateType {
    return vectorTemplateLayer?.template?.type ?? CanvasTemplateType.blank;
  }

  /// Sets or clears the procedural vector template layer.
  ///
  /// Choosing [CanvasTemplateType.blank] removes the vector template layer.
  /// Any other template creates/updates a locked template layer at the bottom
  /// of the stack while preserving the user's active drawing layer.
  void setVectorTemplate(CanvasTemplateType type) {
    if (type == CanvasTemplateType.referenceImage) {
      return;
    }

    final int existingIndex = _layers.indexWhere(
      (DrawingLayer l) => l.id == DrawingLayer.vectorTemplateLayerId,
    );

    if (type == CanvasTemplateType.blank) {
      if (existingIndex < 0) {
        return;
      }
      _layers.removeAt(existingIndex);
      _normalizeOrders();
      if (_activeLayerId == DrawingLayer.vectorTemplateLayerId) {
        _activeLayerId = _pickFallbackActiveLayerId();
      }
      notifyListeners();
      return;
    }

    final CanvasTemplate nextTemplate = CanvasTemplate.vector(type);
    if (existingIndex >= 0) {
      _layers[existingIndex] = _layers[existingIndex].copyWith(
        name: 'Plantilla: ${type.label}',
        isVisible: true,
        template: nextTemplate,
      );
    } else {
      final DrawingLayer created = DrawingLayer(
        id: DrawingLayer.vectorTemplateLayerId,
        name: 'Plantilla: ${type.label}',
        isVisible: true,
        isLocked: true,
        opacity: 0.75,
        order: 0,
        isTemplateLayer: true,
        template: nextTemplate,
      );
      _layers.insert(0, created);
      _normalizeOrders();
    }
    notifyListeners();
  }

  /// Returns the most recently added reference image layer, if any.
  DrawingLayer? get referenceImageLayer {
    for (int i = _layers.length - 1; i >= 0; i--) {
      final DrawingLayer layer = _layers[i];
      if (layer.isTemplateLayer &&
          (layer.template?.isReferenceImage ?? false)) {
        return layer;
      }
    }
    return null;
  }

  /// Adds an imported local gallery image as a locked template/reference layer
  /// with configurable [opacity] (default `0.5`).
  ///
  /// Keeps the user's active drawing layer selected so they can immediately
  /// trace over the imported image.
  DrawingLayer addReferenceImageLayer({
    required String imagePath,
    String name = 'Imagen de referencia',
    double opacity = 0.5,
  }) {
    final DrawingLayer created = DrawingLayer(
      id: DrawingLayer.generateId(),
      name: name,
      isVisible: true,
      isLocked: true,
      opacity: opacity.clamp(0.0, 1.0),
      order: 0,
      isTemplateLayer: true,
      template: CanvasTemplate.referenceImage(imagePath: imagePath),
    );

    // Place right above vector template (if any) and below drawing layers so
    // the user can trace cleanly on top.
    final int insertIndex =
        (_layers.isNotEmpty &&
            _layers.first.id == DrawingLayer.vectorTemplateLayerId)
        ? 1
        : 0;
    _layers.insert(insertIndex, created);
    _normalizeOrders();
    notifyListeners();
    return created;
  }

  /// Applies a remote layer creation or update received over real-time sync.
  void applyRemoteLayerUpsert(DrawingLayer remoteLayer) {
    final int existingIndex = _layers.indexWhere(
      (DrawingLayer l) => l.id == remoteLayer.id,
    );
    if (existingIndex >= 0) {
      _layers[existingIndex] = remoteLayer;
    } else {
      _layers.add(remoteLayer);
    }
    _layers.sort((DrawingLayer a, DrawingLayer b) {
      final int orderCmp = a.order.compareTo(b.order);
      if (orderCmp != 0) {
        return orderCmp;
      }
      return a.id.compareTo(b.id);
    });
    _normalizeOrders();
    notifyListeners();
  }

  /// Applies a remote layer deletion received over real-time sync.
  void applyRemoteLayerDelete(String layerId) {
    final int index = _layers.indexWhere((DrawingLayer l) => l.id == layerId);
    if (index < 0 || !canDeleteLayer(layerId)) {
      return;
    }
    _layers.removeAt(index);
    _normalizeOrders();
    if (_activeLayerId == layerId) {
      _activeLayerId = _pickFallbackActiveLayerId();
    }
    notifyListeners();
  }

  /// Applies an authoritative ordered layer list received from `reorder` or
  /// `full_state_sync` while keeping the local active layer valid.
  void applyRemoteLayersSnapshot(List<DrawingLayer> remoteLayers) {
    if (remoteLayers.isEmpty) {
      return;
    }
    final List<DrawingLayer> sorted = List<DrawingLayer>.from(remoteLayers)
      ..sort((DrawingLayer a, DrawingLayer b) {
        final int orderCmp = a.order.compareTo(b.order);
        if (orderCmp != 0) {
          return orderCmp;
        }
        return a.id.compareTo(b.id);
      });

    _layers
      ..clear()
      ..addAll(sorted);
    _normalizeOrders();

    if (getById(_activeLayerId) == null) {
      _activeLayerId = _pickFallbackActiveLayerId();
    }
    notifyListeners();
  }

  /// Loads a complete layer stack from a persisted [CanvasDocument], ensuring
  /// at least one editable layer exists and selecting a drawable active layer.
  void loadLayers(List<DrawingLayer> documentLayers) {
    if (documentLayers.isEmpty) {
      _layers
        ..clear()
        ..add(
          const DrawingLayer(
            id: DrawingLayer.defaultLayerId,
            name: 'Capa 1',
            isVisible: true,
            isLocked: false,
            opacity: 1.0,
            order: 0,
            isTemplateLayer: false,
          ),
        );
      _activeLayerId = DrawingLayer.defaultLayerId;
      _nextLayerCounter = 2;
      notifyListeners();
      return;
    }

    final List<DrawingLayer> sorted = List<DrawingLayer>.from(documentLayers)
      ..sort((DrawingLayer a, DrawingLayer b) => a.order.compareTo(b.order));
    _layers
      ..clear()
      ..addAll(sorted);
    _normalizeOrders();
    _nextLayerCounter =
        _layers.where((DrawingLayer l) => !l.isTemplateLayer).length + 1;
    _activeLayerId = _pickFallbackActiveLayerId();
    notifyListeners();
  }

  /// Serializes all layers in z-order to JSON maps.
  List<Map<String, dynamic>> toJsonList() {
    return _layers
        .map<Map<String, dynamic>>((DrawingLayer layer) => layer.toJson())
        .toList(growable: false);
  }

  void _normalizeOrders() {
    for (int i = 0; i < _layers.length; i++) {
      if (_layers[i].order != i) {
        _layers[i] = _layers[i].copyWith(order: i);
      }
    }
  }

  String _pickFallbackActiveLayerId() {
    for (int i = _layers.length - 1; i >= 0; i--) {
      if (!_layers[i].isTemplateLayer) {
        return _layers[i].id;
      }
    }
    return _layers.last.id;
  }
}
