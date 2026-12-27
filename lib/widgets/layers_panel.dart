import 'package:material_ui/material_ui.dart';

import '../models/drawing_layer.dart';
import '../models/layer_blend_mode.dart';
import '../state/layer_manager.dart';
import '../sync/sync_message.dart';

/// Callback notifying a sync coordinator of local layer mutations.
typedef LocalLayerMutationCallback =
    void Function(
      LayerUpdateAction action, {
      DrawingLayer? layer,
      String? layerId,
      List<DrawingLayer>? layers,
    });

/// Compact floating panel for creating, deleting, selecting, reordering,
/// locking, hiding, and adjusting opacity of canvas [DrawingLayer]s.
class LayersPanel extends StatelessWidget {
  /// Creates a [LayersPanel].
  const LayersPanel({
    super.key,
    required this.layerManager,
    required this.onDeleteLayer,
    this.onLocalLayerChanged,
  });

  /// Layer manager driving the panel state.
  final LayerManager layerManager;

  /// Callback invoked when the user deletes a layer (so the caller can also
  /// prune strokes belonging to the deleted layer from history).
  final ValueChanged<String> onDeleteLayer;

  /// Optional callback fired after local layer create, update, or reorder.
  final LocalLayerMutationCallback? onLocalLayerChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final List<DrawingLayer> orderedTopToBottom = layerManager.layersTopToBottom;
    final DrawingLayer activeLayer = layerManager.activeLayer;

    return Material(
      color: colors.surface,
      elevation: 8,
      shadowColor: const Color(0x28000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 348, maxHeight: 470),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header + Add layer button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Capas (${orderedTopToBottom.length})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const Key('add_layer_button'),
                    onPressed: () {
                      final DrawingLayer created = layerManager.createLayer();
                      onLocalLayerChanged?.call(
                        LayerUpdateAction.create,
                        layer: created,
                      );
                    },
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text(
                      'Nueva',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Reorderable layers list (top layer first)
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  onReorderItem: (int oldIndex, int newIndex) {
                    layerManager.reorderTopToBottom(oldIndex, newIndex);
                    onLocalLayerChanged?.call(
                      LayerUpdateAction.reorder,
                      layers: layerManager.layers,
                    );
                  },
                  itemCount: orderedTopToBottom.length,
                  itemBuilder: (BuildContext context, int index) {
                    final DrawingLayer layer = orderedTopToBottom[index];
                    final bool isSelected = layer.id == activeLayer.id;
                    final bool canMoveUp = index > 0;
                    final bool canMoveDown =
                        index < orderedTopToBottom.length - 1;
                    final bool canDelete = layerManager.canDeleteLayer(layer.id);

                    return _LayerRowTile(
                      key: ValueKey<String>(layer.id),
                      index: index,
                      layer: layer,
                      isSelected: isSelected,
                      canMoveUp: canMoveUp,
                      canMoveDown: canMoveDown,
                      canDelete: canDelete,
                      onSelect: () => layerManager.selectLayer(layer.id),
                      onMoveUp: () {
                        layerManager.moveLayerUp(layer.id);
                        onLocalLayerChanged?.call(
                          LayerUpdateAction.reorder,
                          layers: layerManager.layers,
                        );
                      },
                      onMoveDown: () {
                        layerManager.moveLayerDown(layer.id);
                        onLocalLayerChanged?.call(
                          LayerUpdateAction.reorder,
                          layers: layerManager.layers,
                        );
                      },
                      onToggleVisibility: () {
                        layerManager.toggleVisibility(layer.id);
                        final DrawingLayer? updated = layerManager.getById(
                          layer.id,
                        );
                        if (updated != null) {
                          onLocalLayerChanged?.call(
                            LayerUpdateAction.update,
                            layer: updated,
                          );
                        }
                      },
                      onToggleLock: () {
                        layerManager.toggleLock(layer.id);
                        final DrawingLayer? updated = layerManager.getById(
                          layer.id,
                        );
                        if (updated != null) {
                          onLocalLayerChanged?.call(
                            LayerUpdateAction.update,
                            layer: updated,
                          );
                        }
                      },
                      onToggleAlphaLock: () {
                        layerManager.toggleAlphaLock(layer.id);
                        final DrawingLayer? updated = layerManager.getById(
                          layer.id,
                        );
                        if (updated != null) {
                          onLocalLayerChanged?.call(
                            LayerUpdateAction.update,
                            layer: updated,
                          );
                        }
                      },
                      onDelete: () => onDeleteLayer(layer.id),
                    );
                  },
                ),
              ),

              const SizedBox(height: 10),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 8),

              // Blend mode selector for selected layer
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Fusión',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<LayerBlendMode>(
                      key: const Key('layer_blend_mode_dropdown'),
                      value: activeLayer.blendMode,
                      isDense: true,
                      borderRadius: BorderRadius.circular(12),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                      items: LayerBlendMode.values
                          .map<DropdownMenuItem<LayerBlendMode>>(
                            (LayerBlendMode mode) =>
                                DropdownMenuItem<LayerBlendMode>(
                                  value: mode,
                                  child: Text(mode.label),
                                ),
                          )
                          .toList(growable: false),
                      onChanged: (LayerBlendMode? next) {
                        if (next == null) {
                          return;
                        }
                        layerManager.setBlendMode(activeLayer.id, next);
                        final DrawingLayer? updated = layerManager.getById(
                          activeLayer.id,
                        );
                        if (updated != null) {
                          onLocalLayerChanged?.call(
                            LayerUpdateAction.update,
                            layer: updated,
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 6),

              // Opacity slider for selected layer
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Opacidad · ${activeLayer.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(activeLayer.opacity * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ],
              ),
              Slider(
                key: const Key('layer_opacity_slider'),
                value: activeLayer.opacity.clamp(0.0, 1.0),
                min: 0.0,
                max: 1.0,
                onChanged: (double value) {
                  layerManager.setOpacity(activeLayer.id, value);
                },
                onChangeEnd: (_) {
                  final DrawingLayer? updated = layerManager.getById(
                    activeLayer.id,
                  );
                  if (updated != null) {
                    onLocalLayerChanged?.call(
                      LayerUpdateAction.update,
                      layer: updated,
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LayerRowTile extends StatelessWidget {
  const _LayerRowTile({
    super.key,
    required this.index,
    required this.layer,
    required this.isSelected,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.canDelete,
    required this.onSelect,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onToggleVisibility,
    required this.onToggleLock,
    required this.onToggleAlphaLock,
    required this.onDelete,
  });

  final int index;
  final DrawingLayer layer;
  final bool isSelected;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool canDelete;
  final VoidCallback onSelect;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onToggleVisibility;
  final VoidCallback onToggleLock;
  final VoidCallback onToggleAlphaLock;
  final VoidCallback onDelete;

  IconData _leadingIcon() {
    if (!layer.isTemplateLayer) {
      return Icons.layers_outlined;
    }
    if (layer.template?.isReferenceImage ?? false) {
      return Icons.image_outlined;
    }
    return Icons.grid_on_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool dimmed = !layer.isVisible;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isSelected
            ? colors.primaryContainer.withValues(alpha: 0.65)
            : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isSelected
                ? colors.primary
                : colors.outlineVariant.withValues(alpha: 0.55),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('layer_item_${layer.id}'),
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: <Widget>[
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Icon(
                      Icons.drag_indicator,
                      size: 16,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                Icon(
                  _leadingIcon(),
                  size: 16,
                  color: dimmed
                      ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                      : (isSelected ? colors.primary : colors.onSurfaceVariant),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        layer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: dimmed
                              ? colors.onSurfaceVariant.withValues(alpha: 0.5)
                              : colors.onSurface,
                        ),
                      ),
                      Text(
                        '${(layer.opacity * 100).round()}%'
                        '${layer.blendMode != LayerBlendMode.normal ? ' · ${layer.blendMode.label}' : ''}'
                        '${layer.alphaLock ? ' · Alfa' : ''}'
                        '${layer.isTemplateLayer ? ' · Plantilla' : ''}'
                        '${layer.isLocked ? ' · Bloqueada' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                _MiniIconButton(
                  buttonKey: Key('layer_up_${layer.id}'),
                  icon: Icons.arrow_upward,
                  tooltip: 'Subir capa',
                  enabled: canMoveUp,
                  onTap: onMoveUp,
                ),
                _MiniIconButton(
                  buttonKey: Key('layer_down_${layer.id}'),
                  icon: Icons.arrow_downward,
                  tooltip: 'Bajar capa',
                  enabled: canMoveDown,
                  onTap: onMoveDown,
                ),
                if (!layer.isTemplateLayer)
                  _MiniIconButton(
                    buttonKey: Key('layer_alpha_lock_${layer.id}'),
                    icon: Icons.tonality,
                    tooltip: layer.alphaLock
                        ? 'Desactivar bloqueo alfa'
                        : 'Activar bloqueo alfa',
                    highlighted: layer.alphaLock,
                    onTap: onToggleAlphaLock,
                  ),
                _MiniIconButton(
                  buttonKey: Key('layer_visibility_${layer.id}'),
                  icon: layer.isVisible
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  tooltip: layer.isVisible ? 'Ocultar capa' : 'Mostrar capa',
                  highlighted: !layer.isVisible,
                  onTap: onToggleVisibility,
                ),
                _MiniIconButton(
                  buttonKey: Key('layer_lock_${layer.id}'),
                  icon: layer.isLocked
                      ? Icons.lock_outline
                      : Icons.lock_open_outlined,
                  tooltip: layer.isLocked ? 'Desbloquear capa' : 'Bloquear capa',
                  highlighted: layer.isLocked,
                  onTap: onToggleLock,
                ),
                _MiniIconButton(
                  buttonKey: Key('layer_delete_${layer.id}'),
                  icon: Icons.delete_outline,
                  tooltip: 'Eliminar capa',
                  enabled: canDelete,
                  onTap: onDelete,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.enabled = true,
    this.highlighted = false,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool enabled;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color iconColor = !enabled
        ? colors.onSurfaceVariant.withValues(alpha: 0.25)
        : (highlighted ? colors.primary : colors.onSurfaceVariant);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 26,
          height: 26,
          child: Icon(icon, size: 15, color: iconColor),
        ),
      ),
    );
  }
}
