import 'package:material_ui/material_ui.dart';

import '../models/brush_type.dart';
import '../sync/sync_service.dart';

/// Compact, non-intrusive floating toolbar docked over the fullscreen canvas.
///
/// Houses brush selection (`pen`, `pencil`, `marker`, `eraser`), color swatch
/// trigger, stroke width/opacity trigger, undo/redo, clear canvas, and the
/// stylus-only palm-rejection toggle.
class FloatingToolbar extends StatelessWidget {
  /// Creates a [FloatingToolbar].
  const FloatingToolbar({
    super.key,
    required this.selectedBrush,
    required this.selectedColor,
    required this.strokeWidth,
    required this.opacity,
    required this.stylusOnly,
    required this.canUndo,
    required this.canRedo,
    required this.hasStrokes,
    required this.isColorPickerOpen,
    required this.isStrokeSettingsOpen,
    this.isLayersPanelOpen = false,
    this.isTemplatesPanelOpen = false,
    this.isSyncPanelOpen = false,
    this.syncSessionInfo = SyncSessionInfo.disconnected,
    required this.onBrushSelected,
    required this.onToggleColorPicker,
    required this.onToggleStrokeSettings,
    this.onToggleLayersPanel,
    this.onToggleTemplatesPanel,
    this.onToggleSyncPanel,
    this.onOpenProjectsGallery,
    required this.onUndo,
    required this.onRedo,
    required this.onClearCanvas,
    required this.onToggleStylusOnly,
  });

  /// Currently selected brush tool.
  final BrushType selectedBrush;

  /// Currently selected ink color.
  final Color selectedColor;

  /// Base stroke width of the active brush.
  final double strokeWidth;

  /// Opacity of the active brush.
  final double opacity;

  /// Whether stylus-only palm rejection mode is active.
  final bool stylusOnly;

  /// Whether the local user can undo a stroke.
  final bool canUndo;

  /// Whether the local user can redo an undone stroke.
  final bool canRedo;

  /// Whether the canvas currently has any visible strokes.
  final bool hasStrokes;

  /// Whether the color picker popover is currently visible.
  final bool isColorPickerOpen;

  /// Whether the stroke width/opacity popover is currently visible.
  final bool isStrokeSettingsOpen;

  /// Whether the layers panel is currently visible.
  final bool isLayersPanelOpen;

  /// Whether the templates panel is currently visible.
  final bool isTemplatesPanelOpen;

  /// Whether the real-time session panel is currently visible.
  final bool isSyncPanelOpen;

  /// Latest real-time sync connection status for the discreet toolbar badge.
  final SyncSessionInfo syncSessionInfo;

  /// Called when a brush icon is tapped.
  final ValueChanged<BrushType> onBrushSelected;

  /// Called when the color swatch button is tapped.
  final VoidCallback onToggleColorPicker;

  /// Called when the stroke settings button is tapped.
  final VoidCallback onToggleStrokeSettings;

  /// Called when the layers panel button is tapped.
  final VoidCallback? onToggleLayersPanel;

  /// Called when the templates panel button is tapped.
  final VoidCallback? onToggleTemplatesPanel;

  /// Called when the session/connect button is tapped.
  final VoidCallback? onToggleSyncPanel;

  /// Called when the projects gallery button is tapped.
  final VoidCallback? onOpenProjectsGallery;

  /// Called when the undo button is tapped.
  final VoidCallback onUndo;

  /// Called when the redo button is tapped.
  final VoidCallback onRedo;

  /// Called when the clear canvas button is tapped.
  final VoidCallback onClearCanvas;

  /// Called when the "Solo lápiz" toggle is tapped.
  final VoidCallback onToggleStylusOnly;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surface.withValues(alpha: 0.94),
      elevation: 4,
      shadowColor: const Color(0x22000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (onOpenProjectsGallery != null) ...<Widget>[
              _BrushButton(
                buttonKey: const Key('projects_gallery_button'),
                icon: Icons.folder_outlined,
                tooltip: 'Mis lienzos',
                isSelected: false,
                onTap: onOpenProjectsGallery!,
              ),
              const _ToolbarDivider(),
            ],
            _BrushButton(
              buttonKey: const Key('brush_pen'),
              icon: Icons.drive_file_rename_outline,
              tooltip: BrushType.pen.label,
              isSelected: selectedBrush == BrushType.pen,
              onTap: () => onBrushSelected(BrushType.pen),
            ),
            _BrushButton(
              buttonKey: const Key('brush_pencil'),
              icon: Icons.draw_outlined,
              tooltip: BrushType.pencil.label,
              isSelected: selectedBrush == BrushType.pencil,
              onTap: () => onBrushSelected(BrushType.pencil),
            ),
            _BrushButton(
              buttonKey: const Key('brush_marker'),
              icon: Icons.brush_outlined,
              tooltip: BrushType.marker.label,
              isSelected: selectedBrush == BrushType.marker,
              onTap: () => onBrushSelected(BrushType.marker),
            ),
            _BrushButton(
              buttonKey: const Key('brush_eraser'),
              icon: Icons.auto_fix_normal,
              tooltip: BrushType.eraser.label,
              isSelected: selectedBrush == BrushType.eraser,
              onTap: () => onBrushSelected(BrushType.eraser),
            ),

            const _ToolbarDivider(),

            // Color selector trigger
            Tooltip(
              message: 'Color',
              child: InkWell(
                key: const Key('color_picker_button'),
                borderRadius: BorderRadius.circular(18),
                onTap: onToggleColorPicker,
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isColorPickerOpen
                        ? colors.primaryContainer
                        : const Color(0x00000000),
                  ),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: selectedColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isColorPickerOpen
                            ? colors.primary
                            : colors.outlineVariant,
                        width: isColorPickerOpen ? 2.2 : 1.4,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(width: 2),

            // Stroke width & opacity trigger
            Tooltip(
              message: 'Grosor y opacidad',
              child: InkWell(
                key: const Key('stroke_settings_button'),
                borderRadius: BorderRadius.circular(16),
                onTap: onToggleStrokeSettings,
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: isStrokeSettingsOpen
                        ? colors.primaryContainer
                        : const Color(0x00000000),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: Center(
                          child: Container(
                            width: (4.0 + (strokeWidth * 0.32)).clamp(5.0, 16.0),
                            height: (4.0 + (strokeWidth * 0.32)).clamp(5.0, 16.0),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  (selectedBrush == BrushType.eraser
                                          ? colors.onSurfaceVariant
                                          : selectedColor)
                                      .withValues(
                                        alpha: selectedBrush == BrushType.eraser
                                            ? 0.65
                                            : opacity.clamp(0.2, 1.0),
                                      ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${strokeWidth.round()}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isStrokeSettingsOpen
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const _ToolbarDivider(),

            // Undo / Redo / Clear
            _ToolbarActionButton(
              buttonKey: const Key('undo_button'),
              icon: Icons.undo,
              tooltip: 'Deshacer',
              enabled: canUndo,
              onTap: onUndo,
            ),
            _ToolbarActionButton(
              buttonKey: const Key('redo_button'),
              icon: Icons.redo,
              tooltip: 'Rehacer',
              enabled: canRedo,
              onTap: onRedo,
            ),
            _ToolbarActionButton(
              buttonKey: const Key('clear_canvas_button'),
              icon: Icons.delete_outline,
              tooltip: 'Limpiar lienzo',
              enabled: hasStrokes,
              onTap: onClearCanvas,
            ),

            if (onToggleLayersPanel != null ||
                onToggleTemplatesPanel != null) ...<Widget>[
              const _ToolbarDivider(),
              if (onToggleLayersPanel != null)
                _BrushButton(
                  buttonKey: const Key('layers_panel_button'),
                  icon: Icons.layers_outlined,
                  tooltip: 'Capas',
                  isSelected: isLayersPanelOpen,
                  onTap: onToggleLayersPanel!,
                ),
              if (onToggleTemplatesPanel != null)
                _BrushButton(
                  buttonKey: const Key('templates_panel_button'),
                  icon: Icons.grid_on_outlined,
                  tooltip: 'Plantillas',
                  isSelected: isTemplatesPanelOpen,
                  onTap: onToggleTemplatesPanel!,
                ),
            ],

            if (onToggleSyncPanel != null) ...<Widget>[
              const _ToolbarDivider(),
              _SyncStatusChip(
                sessionInfo: syncSessionInfo,
                isOpen: isSyncPanelOpen,
                onTap: onToggleSyncPanel!,
              ),
            ],

            const _ToolbarDivider(),

            // Stylus-only palm rejection toggle
            _StylusOnlyChip(
              stylusOnly: stylusOnly,
              onTap: onToggleStylusOnly,
            ),
          ],
        ),
      ),
    );
  }
}

class _BrushButton extends StatelessWidget {
  const _BrushButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.isSelected,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(17),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSelected
                ? colors.primaryContainer
                : const Color(0x00000000),
          ),
          child: Icon(
            icon,
            size: 18,
            color: isSelected
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ToolbarActionButton extends StatelessWidget {
  const _ToolbarActionButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(17),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(
            icon,
            size: 18,
            color: enabled
                ? colors.onSurface
                : colors.onSurfaceVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

class _StylusOnlyChip extends StatelessWidget {
  const _StylusOnlyChip({required this.stylusOnly, required this.onTap});

  final bool stylusOnly;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color bg = stylusOnly
        ? colors.primary
        : colors.surfaceContainerHighest.withValues(alpha: 0.65);
    final Color fg = stylusOnly ? colors.onPrimary : colors.onSurfaceVariant;

    return Tooltip(
      message: stylusOnly
          ? 'Modo solo lápiz activado (rechazo de palma)'
          : 'Modo lápiz y dedo activado',
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('stylus_only_toggle'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  stylusOnly ? Icons.edit : Icons.touch_app,
                  size: 14,
                  color: fg,
                ),
                const SizedBox(width: 5),
                Text(
                  'Solo lápiz',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fg,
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

class _SyncStatusChip extends StatelessWidget {
  const _SyncStatusChip({
    required this.sessionInfo,
    required this.isOpen,
    required this.onTap,
  });

  final SyncSessionInfo sessionInfo;
  final bool isOpen;
  final VoidCallback onTap;

  Color _dotColor() {
    return switch (sessionInfo.connectionState) {
      SyncConnectionState.disconnected => const Color(0xFF94A3B8),
      SyncConnectionState.connecting ||
      SyncConnectionState.reconnecting => const Color(0xFFF59E0B),
      SyncConnectionState.connected => const Color(0xFF16A34A),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool connected = sessionInfo.isConnected;
    final String label = connected
        ? '${sessionInfo.participantCount}/${sessionInfo.maxParticipants}'
        : 'Sesión';

    return Tooltip(
      message: 'Sesión / Conectar (${sessionInfo.statusLabel})',
      child: Material(
        color: isOpen
            ? colors.primaryContainer
            : colors.surfaceContainerHighest.withValues(alpha: 0.65),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('sync_session_button'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _dotColor(),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isOpen
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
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

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: colors.outlineVariant.withValues(alpha: 0.7),
    );
  }
}
