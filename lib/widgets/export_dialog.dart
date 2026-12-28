import 'package:material_ui/material_ui.dart';

import '../export/export_options.dart';

/// Modal dialog for configuring and triggering offscreen canvas export
/// (`PNG` / `JPG`, `1x` / `2x`, optional background and templates, Save / Share).
class ExportDialog extends StatefulWidget {
  /// Creates an [ExportDialog].
  const ExportDialog({
    super.key,
    required this.logicalSize,
    required this.onSave,
    required this.onShare,
    this.activeLayerName,
  });

  /// Logical viewport dimensions used to preview exported pixel resolution.
  final Size logicalSize;

  /// Optional name of the active layer displayed on the layer-scope selector.
  final String? activeLayerName;

  /// Saves the rendered image to device storage and returns a status message.
  final Future<String> Function(ExportOptions options) onSave;

  /// Renders, saves, and opens the native OS share sheet.
  final Future<void> Function(ExportOptions options) onShare;

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  ExportOptions _options = const ExportOptions();
  bool _busy = false;
  String? _statusMessage;
  bool _isError = false;

  Future<void> _handleSave() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      final String message = await widget.onSave(_options);
      if (mounted) {
        setState(() {
          _statusMessage = message;
          _isError = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Error al exportar: $error';
          _isError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleShare() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      await widget.onShare(_options);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Error al compartir: $error';
          _isError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int outWidth = (widget.logicalSize.width * _options.scale.factor)
        .round();
    final int outHeight = (widget.logicalSize.height * _options.scale.factor)
        .round();
    final bool supportsTransparency = _options.format.supportsTransparency;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Exportar lienzo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Format selector (PNG / JPG / SVG)
              Text(
                'Formato',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _ChoicePill(
                      pillKey: const Key('export_format_png'),
                      label: 'PNG',
                      subtitle: 'Sin pérdida',
                      selected: _options.format == ExportFormat.png,
                      onTap: () => setState(() {
                        _options = _options.copyWith(format: ExportFormat.png);
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChoicePill(
                      pillKey: const Key('export_format_jpg'),
                      label: 'JPG',
                      subtitle: 'Ligero',
                      selected: _options.format == ExportFormat.jpg,
                      onTap: () => setState(() {
                        _options = _options.copyWith(format: ExportFormat.jpg);
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChoicePill(
                      pillKey: const Key('export_format_svg'),
                      label: 'SVG',
                      subtitle: 'Vectorial',
                      selected: _options.format == ExportFormat.svg,
                      onTap: () => setState(() {
                        _options = _options.copyWith(format: ExportFormat.svg);
                      }),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Layer scope selector (All visible vs Active layer only)
              Text(
                'Capas a exportar',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _ChoicePill(
                      pillKey: const Key('export_scope_all'),
                      label: 'Todas',
                      subtitle: 'Capas visibles',
                      selected:
                          _options.layerScope == ExportLayerScope.allVisible,
                      onTap: () => setState(() {
                        _options = _options.copyWith(
                          layerScope: ExportLayerScope.allVisible,
                        );
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChoicePill(
                      pillKey: const Key('export_scope_active'),
                      label: 'Capa activa',
                      subtitle: widget.activeLayerName ?? 'Solo seleccionada',
                      selected:
                          _options.layerScope ==
                          ExportLayerScope.activeLayerOnly,
                      onTap: () => setState(() {
                        _options = _options.copyWith(
                          layerScope: ExportLayerScope.activeLayerOnly,
                        );
                      }),
                    ),
                  ),
                ],
              ),

              if (!_options.format.isVector) ...<Widget>[
                const SizedBox(height: 14),

                // Resolution selector (1x / 2x)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Resolución',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '$outWidth × $outHeight px',
                      key: const Key('export_resolution_label'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ChoicePill(
                        pillKey: const Key('export_scale_1x'),
                        label: '1x',
                        subtitle: 'Estándar',
                        selected: _options.scale == ExportScale.x1,
                        onTap: () => setState(() {
                          _options = _options.copyWith(scale: ExportScale.x1);
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ChoicePill(
                        pillKey: const Key('export_scale_2x'),
                        label: '2x',
                        subtitle: 'Alta nitidez',
                        selected: _options.scale == ExportScale.x2,
                        onTap: () => setState(() {
                          _options = _options.copyWith(scale: ExportScale.x2);
                        }),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 4),

              // Background & template switches
              SwitchListTile(
                key: const Key('export_include_background'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Incluir fondo',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  supportsTransparency
                      ? 'Desactívalo para PNG transparente'
                      : 'JPG requiere fondo sólido',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                value: _options.effectiveIncludeBackground,
                onChanged: supportsTransparency
                    ? (bool value) => setState(() {
                        _options = _options.copyWith(includeBackground: value);
                      })
                    : null,
              ),
              SwitchListTile(
                key: const Key('export_include_templates'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Incluir plantillas y guías',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  'Cuadrículas o imagen de referencia visibles',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                value: _options.includeTemplates,
                onChanged: (bool value) => setState(() {
                  _options = _options.copyWith(includeTemplates: value);
                }),
              ),

              if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  key: const Key('export_status_message'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isError
                        ? colors.errorContainer
                        : colors.primaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      fontSize: 11,
                      color: _isError
                          ? colors.onErrorContainer
                          : colors.onPrimaryContainer,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Save & Share actions
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('export_save_button'),
                      onPressed: _busy ? null : _handleSave,
                      icon: _busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_alt_outlined, size: 17),
                      label: const Text('Guardar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('export_share_button'),
                      onPressed: _busy ? null : _handleShare,
                      icon: const Icon(Icons.share_outlined, size: 17),
                      label: const Text('Compartir'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.pillKey,
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final Key pillKey;
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.7)
          : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? colors.primary
              : colors.outlineVariant.withValues(alpha: 0.6),
          width: selected ? 1.6 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: pillKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? colors.primary : colors.onSurface,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 10,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
