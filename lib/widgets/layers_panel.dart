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
    this.localAuthorId = 'local-user',
    this.onDuplicateLayer,
    this.onLocalLayerChanged,
  });

  /// Layer manager driving the panel state.
  final LayerManager layerManager;

  /// Callback invoked when the user deletes a layer (so the caller can also
  /// prune strokes belonging to the deleted layer from history).
  final ValueChanged<String> onDeleteLayer;

  /// Local user `authorId` used to evaluate personal layer ownership and
  /// toggle `Compartida / Solo mía`.
  final String localAuthorId;

  /// Optional callback invoked when the user taps "Duplicar" to duplicate a
  /// layer along with its strokes.
  final ValueChanged<String>? onDuplicateLayer;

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
        constraints: const BoxConstraints(maxWidth: 372, maxHeight: 500),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header + Duplicate + Add layer buttons
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  Text(
                    'Capas (${orderedTopToBottom.length})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (onDuplicateLayer != null) ...<Widget>[
                        OutlinedButton.icon(
                          key: const Key('duplicate_layer_button'),
                          onPressed: () => onDuplicateLayer!(activeLayer.id),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.copy_all_outlined, size: 15),
                          label: const Text(
                            'Duplicar',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      FilledButton.tonalIcon(
                        key: const Key('add_layer_button'),
                        onPressed: () {
                          final DrawingLayer created = layerManager
                              .createLayer();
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
                      localAuthorId: localAuthorId,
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

              // Personal vs Shared toggle + Blend mode selector for selected layer
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  if (!activeLayer.isTemplateLayer)
                    _LayerSharingToggleChip(
                      layer: activeLayer,
                      localAuthorId: localAuthorId,
                      onToggle: () {
                        final bool changed = layerManager.toggleLayerSharing(
                          activeLayer.id,
                          requesterAuthorId: localAuthorId,
                        );
                        if (changed) {
                          final DrawingLayer? updated = layerManager.getById(
                            activeLayer.id,
                          );
                          if (updated != null) {
                            onLocalLayerChanged?.call(
                              LayerUpdateAction.update,
                              layer: updated,
                            );
                          }
                        }
                      },
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'Fusión:',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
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
    required this.localAuthorId,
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
  final String localAuthorId;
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
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              layer.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: dimmed
                                    ? colors.onSurfaceVariant.withValues(
                                        alpha: 0.5,
                                      )
                                    : colors.onSurface,
                              ),
                            ),
                          ),
                          if (!layer.isTemplateLayer) ...<Widget>[
                            const SizedBox(width: 4),
                            Tooltip(
                              message: layer.isPersonal
                                  ? (layer.ownerId == localAuthorId
                                        ? 'Capa personal (solo mía)'
                                        : 'Capa personal de otro usuario')
                                  : 'Capa compartida',
                              child: Icon(
                                layer.isPersonal
                                    ? Icons.person_outline
                                    : Icons.group_outlined,
                                key: Key('layer_scope_badge_${layer.id}'),
                                size: 13,
                                color: layer.isPersonal
                                    ? (layer.ownerId == localAuthorId
                                          ? colors.primary
                                          : colors.error)
                                    : colors.onSurfaceVariant.withValues(
                                        alpha: 0.75,
                                      ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        '${(layer.opacity * 100).round()}%'
                        '${!layer.isTemplateLayer ? (layer.isPersonal ? (layer.ownerId == localAuthorId ? ' · Solo mía' : ' · Personal') : ' · Compartida') : ''}'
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

class _LayerSharingToggleChip extends StatelessWidget {
  const _LayerSharingToggleChip({
    required this.layer,
    required this.localAuthorId,
    required this.onToggle,
  });

  final DrawingLayer layer;
  final String localAuthorId;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isPersonal = layer.isPersonal;
    final bool isOwnedByOther = isPersonal && layer.ownerId != localAuthorId;
    final String label = isOwnedByOther
        ? 'Personal (ajena)'
        : (isPersonal ? 'Solo mía' : 'Compartida');

    return Tooltip(
      message: isOwnedByOther
          ? 'Solo el dueño de esta capa puede cambiar su visibilidad de edición'
          : (isPersonal
                ? 'Cambiar a capa compartida (ambos pueden dibujar)'
                : 'Cambiar a capa personal (solo tú puedes dibujar)'),
      child: Material(
        color: isPersonal
            ? (isOwnedByOther
                  ? colors.errorContainer.withValues(alpha: 0.45)
                  : colors.primaryContainer.withValues(alpha: 0.7))
            : colors.surfaceContainerHighest.withValues(alpha: 0.65),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('layer_share_toggle_${layer.id}'),
          onTap: isOwnedByOther ? null : onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  isPersonal ? Icons.person_outline : Icons.group_outlined,
                  size: 14,
                  color: isOwnedByOther
                      ? colors.error
                      : (isPersonal ? colors.primary : colors.onSurfaceVariant),
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isOwnedByOther
                        ? colors.error
                        : (isPersonal ? colors.primary : colors.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
