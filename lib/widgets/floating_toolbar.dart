import 'package:material_ui/material_ui.dart';

import '../models/brush_type.dart';
import '../models/symmetry_mode.dart';
import '../sync/sync_service.dart';

/// Ergonomic, compact floating toolbar for Android tablets that adapts cleanly
/// to horizontal (`top`, `bottom`, `floating`) or vertical (`left`, `right`)
/// docking orientations for both right-handed and left-handed users.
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
    this.isSymmetryPanelOpen = false,
    this.isSyncPanelOpen = false,
    this.isEyedropperActive = false,
    this.isFillToolActive = false,
    this.isLassoToolActive = false,
    this.symmetryMode = SymmetryMode.off,
    this.syncSessionInfo = SyncSessionInfo.disconnected,
    this.axis = Axis.horizontal,
    required this.onBrushSelected,
    this.onToggleFillTool,
    this.onToggleLassoTool,
    required this.onToggleColorPicker,
    this.onToggleEyedropper,
    required this.onToggleStrokeSettings,
    this.onToggleLayersPanel,
    this.onToggleTemplatesPanel,
    this.onToggleSymmetryPanel,
    this.onToggleSyncPanel,
    this.onOpenProjectsGallery,
    this.onOpenExportDialog,
    this.onOpenTimelapse,
    this.onToggleZenMode,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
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

  /// Whether the symmetry panel is currently visible.
  final bool isSymmetryPanelOpen;

  /// Whether the real-time session panel is currently visible.
  final bool isSyncPanelOpen;

  /// Whether the eyedropper pixel-sampling tool is currently active.
  final bool isEyedropperActive;

  /// Whether the paint-bucket flood-fill tool is currently active.
  final bool isFillToolActive;

  /// Whether the freehand lasso selection & transform tool is currently active.
  final bool isLassoToolActive;

  /// Currently active symmetry mode (highlights the symmetry icon when active).
  final SymmetryMode symmetryMode;

  /// Latest real-time sync connection status for the discreet toolbar badge.
  final SyncSessionInfo syncSessionInfo;

  /// Layout axis (`Axis.horizontal` for top/bottom/floating, `Axis.vertical`
  /// for left/right docked edges).
  final Axis axis;

  /// Called when a brush icon is tapped.
  final ValueChanged<BrushType> onBrushSelected;

  /// Called when the paint-bucket fill button is tapped.
  final VoidCallback? onToggleFillTool;

  /// Called when the freehand lasso selection button is tapped.
  final VoidCallback? onToggleLassoTool;

  /// Called when the color swatch button is tapped.
  final VoidCallback onToggleColorPicker;

  /// Called when the quick eyedropper button is tapped.
  final VoidCallback? onToggleEyedropper;

  /// Called when the stroke settings button is tapped.
  final VoidCallback onToggleStrokeSettings;

  /// Called when the layers panel button is tapped.
  final VoidCallback? onToggleLayersPanel;

  /// Called when the templates panel button is tapped.
  final VoidCallback? onToggleTemplatesPanel;

  /// Called when the symmetry panel button is tapped.
  final VoidCallback? onToggleSymmetryPanel;

  /// Called when the session/connect button is tapped.
  final VoidCallback? onToggleSyncPanel;

  /// Called when the projects gallery button is tapped.
  final VoidCallback? onOpenProjectsGallery;

  /// Called when the export button is tapped.
  final VoidCallback? onOpenExportDialog;

  /// Called when the "Ver Timelapse" button is tapped.
  final VoidCallback? onOpenTimelapse;

  /// Called when the Zen / distraction-free toggle button is tapped.
  final VoidCallback? onToggleZenMode;

  /// Optional drag handle callbacks for dragging and edge-docking the toolbar.
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;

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
    final bool isVertical = axis == Axis.vertical;

    final List<Widget> items = <Widget>[
      if (onDragUpdate != null) ...<Widget>[
        Tooltip(
          message: 'Arrastrar para acoplar a cualquier borde',
          child: GestureDetector(
            key: const Key('toolbar_drag_handle'),
            behavior: HitTestBehavior.opaque,
            onPanStart: onDragStart,
            onPanUpdate: onDragUpdate,
            onPanEnd: onDragEnd,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isVertical ? 6 : 4,
                vertical: isVertical ? 4 : 6,
              ),
              child: Icon(
                isVertical ? Icons.drag_handle : Icons.drag_indicator,
                size: 16,
                color: colors.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ),
          ),
        ),
      ],
      if (onOpenProjectsGallery != null) ...<Widget>[
        _BrushButton(
          buttonKey: const Key('projects_gallery_button'),
          icon: Icons.folder_outlined,
          tooltip: 'Mis lienzos',
          isSelected: false,
          onTap: onOpenProjectsGallery!,
        ),
        _ToolbarDivider(axis: axis),
      ],
      _BrushButton(
        buttonKey: const Key('brush_pen'),
        icon: Icons.drive_file_rename_outline,
        tooltip: BrushType.pen.label,
        isSelected:
            !isFillToolActive &&
            !isLassoToolActive &&
            !isEyedropperActive &&
            selectedBrush == BrushType.pen,
        onTap: () => onBrushSelected(BrushType.pen),
      ),
      _BrushButton(
        buttonKey: const Key('brush_pencil'),
        icon: Icons.draw_outlined,
        tooltip: BrushType.pencil.label,
        isSelected:
            !isFillToolActive &&
            !isLassoToolActive &&
            !isEyedropperActive &&
            selectedBrush == BrushType.pencil,
        onTap: () => onBrushSelected(BrushType.pencil),
      ),
      _BrushButton(
        buttonKey: const Key('brush_marker'),
        icon: Icons.brush_outlined,
        tooltip: BrushType.marker.label,
        isSelected:
            !isFillToolActive &&
            !isLassoToolActive &&
            !isEyedropperActive &&
            selectedBrush == BrushType.marker,
        onTap: () => onBrushSelected(BrushType.marker),
      ),
      _BrushButton(
        buttonKey: const Key('brush_airbrush'),
        icon: Icons.blur_on,
        tooltip: BrushType.airbrush.label,
        isSelected:
            !isFillToolActive &&
            !isLassoToolActive &&
            !isEyedropperActive &&
            selectedBrush == BrushType.airbrush,
        onTap: () => onBrushSelected(BrushType.airbrush),
      ),
      _BrushButton(
        buttonKey: const Key('brush_eraser'),
        icon: Icons.auto_fix_normal,
        tooltip: BrushType.eraser.label,
        isSelected:
            !isFillToolActive &&
            !isLassoToolActive &&
            !isEyedropperActive &&
            selectedBrush == BrushType.eraser,
        onTap: () => onBrushSelected(BrushType.eraser),
      ),
      if (onToggleFillTool != null)
        _BrushButton(
          buttonKey: const Key('tool_fill_button'),
          icon: Icons.format_color_fill_outlined,
          tooltip: 'Bote de pintura',
          isSelected: isFillToolActive,
          onTap: onToggleFillTool!,
        ),
      if (onToggleLassoTool != null)
        _BrushButton(
          buttonKey: const Key('tool_lasso_button'),
          icon: Icons.highlight_alt,
          tooltip: 'Lazo / Seleccionar y transformar',
          isSelected: isLassoToolActive,
          onTap: onToggleLassoTool!,
        ),

      _ToolbarDivider(axis: axis),

      // Color selector trigger
      Tooltip(
        message: 'Color',
        child: InkWell(
          key: const Key('color_picker_button'),
          borderRadius: BorderRadius.circular(18),
          onTap: onToggleColorPicker,
          child: Container(
            width: 32,
            height: 32,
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

      if (onToggleEyedropper != null)
        _BrushButton(
          buttonKey: const Key('eyedropper_button'),
          icon: Icons.colorize_outlined,
          tooltip: 'Cuentagotas',
          isSelected: isEyedropperActive,
          onTap: onToggleEyedropper!,
        ),

      SizedBox(width: isVertical ? 0 : 2, height: isVertical ? 2 : 0),

      // Stroke width & opacity trigger
      Tooltip(
        message: 'Grosor y opacidad',
        child: InkWell(
          key: const Key('stroke_settings_button'),
          borderRadius: BorderRadius.circular(16),
          onTap: onToggleStrokeSettings,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 6),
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
                                      : opacity.clamp(0.25, 1.0),
                                ),
                      ),
                    ),
                  ),
                ),
                if (!isVertical) ...<Widget>[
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
              ],
            ),
          ),
        ),
      ),

      _ToolbarDivider(axis: axis),

      // Undo / Redo / Clear
      _ToolbarActionButton(
        buttonKey: const Key('undo_button'),
        icon: Icons.undo,
        tooltip: 'Deshacer (toque de 2 dedos)',
        enabled: canUndo,
        onTap: onUndo,
      ),
      _ToolbarActionButton(
        buttonKey: const Key('redo_button'),
        icon: Icons.redo,
        tooltip: 'Rehacer (toque de 3 dedos)',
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
        _ToolbarDivider(axis: axis),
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
        if (onToggleSymmetryPanel != null)
          _BrushButton(
            buttonKey: const Key('symmetry_panel_button'),
            icon: Icons.flip,
            tooltip: 'Simetría (${symmetryMode.label})',
            isSelected:
                isSymmetryPanelOpen || symmetryMode != SymmetryMode.off,
            onTap: onToggleSymmetryPanel!,
          ),
      ],

      if (onOpenExportDialog != null)
        _BrushButton(
          buttonKey: const Key('export_canvas_button'),
          icon: Icons.ios_share_outlined,
          tooltip: 'Exportar imagen',
          isSelected: false,
          onTap: onOpenExportDialog!,
        ),

      if (onOpenTimelapse != null)
        _BrushButton(
          buttonKey: const Key('timelapse_button'),
          icon: Icons.movie_creation_outlined,
          tooltip: 'Ver Timelapse',
          isSelected: false,
          onTap: onOpenTimelapse!,
        ),

      if (onToggleSyncPanel != null) ...<Widget>[
        _ToolbarDivider(axis: axis),
        _SyncStatusChip(
          sessionInfo: syncSessionInfo,
          isOpen: isSyncPanelOpen,
          compact: isVertical,
          onTap: onToggleSyncPanel!,
        ),
      ],

      _ToolbarDivider(axis: axis),

      // Stylus-only palm rejection toggle
      _StylusOnlyChip(
        stylusOnly: stylusOnly,
        compact: isVertical,
        onTap: onToggleStylusOnly,
      ),

      if (onToggleZenMode != null) ...<Widget>[
        SizedBox(width: isVertical ? 0 : 4, height: isVertical ? 4 : 0),
        _BrushButton(
          buttonKey: const Key('zen_mode_button'),
          icon: Icons.fullscreen,
          tooltip: 'Pantalla limpia (Zen)',
          isSelected: false,
          onTap: onToggleZenMode!,
        ),
      ],
    ];

    return Material(
      color: colors.surface.withValues(alpha: 0.94),
      elevation: 6,
      shadowColor: const Color(0x55000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: axis,
        padding: EdgeInsets.symmetric(
          horizontal: isVertical ? 5 : 6,
          vertical: isVertical ? 6 : 5,
        ),
        child: isVertical
            ? Column(mainAxisSize: MainAxisSize.min, children: items)
            : Row(mainAxisSize: MainAxisSize.min, children: items),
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
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSelected
                ? colors.primaryContainer
                : const Color(0x00000000),
          ),
          child: Icon(
            icon,
            size: 16,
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
          width: 26,
          height: 26,
          child: Icon(
            icon,
            size: 16,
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
  const _StylusOnlyChip({
    required this.stylusOnly,
    required this.compact,
    required this.onTap,
  });

  final bool stylusOnly;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color bg = stylusOnly
        ? colors.primary
        : colors.surfaceContainerHighest.withValues(alpha: 0.7);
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
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  stylusOnly ? Icons.edit : Icons.touch_app,
                  size: 14,
                  color: fg,
                ),
                if (!compact) ...<Widget>[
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
    required this.compact,
    required this.onTap,
  });

  final SyncSessionInfo sessionInfo;
  final bool isOpen;
  final bool compact;
  final VoidCallback onTap;

  Color _dotColor() {
    return switch (sessionInfo.connectionState) {
      SyncConnectionState.disconnected => const Color(0xFF94A3B8),
      SyncConnectionState.connecting ||
      SyncConnectionState.reconnecting => const Color(0xFFF59E0B),
      SyncConnectionState.connected => const Color(0xFF22C55E),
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
            : colors.surfaceContainerHighest.withValues(alpha: 0.7),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('sync_session_button'),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 9,
              vertical: 7,
            ),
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
                if (!compact) ...<Widget>[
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider({required this.axis});

  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isVertical = axis == Axis.vertical;
    return Container(
      width: isVertical ? 18 : 1,
      height: isVertical ? 1 : 18,
      margin: EdgeInsets.symmetric(
        horizontal: isVertical ? 0 : 2.5,
        vertical: isVertical ? 2.5 : 0,
      ),
      color: colors.outlineVariant.withValues(alpha: 0.7),
    );
  }
}
