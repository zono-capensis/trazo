import 'package:material_ui/material_ui.dart';

import '../canvas/template_renderer.dart';
import '../models/canvas_template.dart';
import '../models/drawing_layer.dart';
import '../state/layer_manager.dart';
import '../sync/sync_message.dart';
import 'layers_panel.dart' show LocalLayerMutationCallback;

/// Compact floating modal/popover for selecting procedural vector templates
/// and importing a local gallery reference image with opacity control.
class TemplatesPanel extends StatelessWidget {
  /// Creates a [TemplatesPanel].
  const TemplatesPanel({
    super.key,
    required this.layerManager,
    required this.onImportReferenceImage,
    this.onLocalLayerChanged,
  });

  /// Layer manager tracking active vector and reference template layers.
  final LayerManager layerManager;

  /// Callback invoked when the user taps "Importar imagen".
  final VoidCallback onImportReferenceImage;

  /// Optional callback fired after local template layer changes.
  final LocalLayerMutationCallback? onLocalLayerChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final CanvasTemplateType activeType = layerManager.activeVectorTemplateType;
    final DrawingLayer? vectorLayer = layerManager.vectorTemplateLayer;
    final DrawingLayer? referenceLayer = layerManager.referenceImageLayer;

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
        constraints: const BoxConstraints(maxWidth: 332, maxHeight: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Plantillas vectoriales',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 10),

              // 3x2 grid of procedural vector templates
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.05,
                children: CanvasTemplateType.vectorTemplates
                    .map<Widget>(
                      (CanvasTemplateType type) => _TemplateThumbnailCard(
                        type: type,
                        isSelected: activeType == type,
                        onTap: () {
                          layerManager.setVectorTemplate(type);
                          if (type == CanvasTemplateType.blank) {
                            onLocalLayerChanged?.call(
                              LayerUpdateAction.delete,
                              layerId: DrawingLayer.vectorTemplateLayerId,
                            );
                          } else {
                            final DrawingLayer? updated =
                                layerManager.vectorTemplateLayer;
                            if (updated != null) {
                              onLocalLayerChanged?.call(
                                LayerUpdateAction.update,
                                layer: updated,
                              );
                            }
                          }
                        },
                      ),
                    )
                    .toList(growable: false),
              ),

              if (vectorLayer != null) ...<Widget>[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Opacidad de plantilla',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${(vectorLayer.opacity * 100).round()}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
                Slider(
                  key: const Key('vector_template_opacity_slider'),
                  value: vectorLayer.opacity.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  onChanged: (double value) {
                    layerManager.setOpacity(vectorLayer.id, value);
                  },
                ),
              ],

              const SizedBox(height: 8),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 10),

              // Reference image section
              Text(
                'Imagen de referencia',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const Key('import_reference_image_button'),
                onPressed: onImportReferenceImage,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('Importar imagen'),
              ),

              if (referenceLayer != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.image_outlined,
                            size: 16,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              referenceLayer.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('remove_reference_image_button'),
                            visualDensity: VisualDensity.compact,
                            iconSize: 16,
                            tooltip: 'Quitar imagen de referencia',
                            onPressed: () =>
                                layerManager.deleteLayer(referenceLayer.id),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            'Opacidad de referencia',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '${(referenceLayer.opacity * 100).round()}%',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        key: const Key('reference_image_opacity_slider'),
                        value: referenceLayer.opacity.clamp(0.0, 1.0),
                        min: 0.0,
                        max: 1.0,
                        onChanged: (double value) {
                          layerManager.setOpacity(referenceLayer.id, value);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplateThumbnailCard extends StatelessWidget {
  const _TemplateThumbnailCard({
    required this.type,
    required this.isSelected,
    required this.onTap,
  });

  final CanvasTemplateType type;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: isSelected
          ? colors.primaryContainer.withValues(alpha: 0.5)
          : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? colors.primary
              : colors.outlineVariant.withValues(alpha: 0.65),
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('template_${type.name}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: <Widget>[
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CustomPaint(
                    painter: _TemplateThumbPainter(type: type),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                type.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplateThumbPainter extends CustomPainter {
  const _TemplateThumbPainter({required this.type});

  final CanvasTemplateType type;
  static const TemplateRenderer _renderer = TemplateRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    _renderer.paintThumbnail(canvas, size, type);
  }

  @override
  bool shouldRepaint(covariant _TemplateThumbPainter oldDelegate) {
    return oldDelegate.type != type;
  }
}
