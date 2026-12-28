import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/stroke_transform.dart';

/// Compact floating dark-mode action bar displayed whenever one or more
/// strokes are selected with the Lasso tool.
///
/// Exposes **Confirmar** (commits transform to history), **Duplicar**,
/// **Eliminar**, and **Cancelar** (discards uncommitted transform & deselects).
class SelectionActionBar extends StatelessWidget {
  /// Creates a [SelectionActionBar].
  const SelectionActionBar({
    super.key,
    required this.selectedCount,
    required this.transform,
    required this.onConfirm,
    required this.onDuplicate,
    required this.onDelete,
    required this.onCancel,
    this.onFlipHorizontal,
    this.onFlipVertical,
  });

  /// Number of strokes currently selected.
  final int selectedCount;

  /// Current interactive transform for displaying scale/rotation feedback.
  final StrokeTransform transform;

  /// Commits the transform to real stroke geometry and records Undo/Redo.
  final VoidCallback onConfirm;

  /// Duplicates the selected strokes and records Undo/Redo.
  final VoidCallback onDuplicate;

  /// Deletes the selected strokes and records Undo/Redo.
  final VoidCallback onDelete;

  /// Cancels any uncommitted transform and clears selection.
  final VoidCallback onCancel;

  /// Mirrors the active selection horizontally across its center.
  final VoidCallback? onFlipHorizontal;

  /// Mirrors the active selection vertically across its center.
  final VoidCallback? onFlipVertical;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int scalePct = (transform.scale * 100).round();
    final int rotDeg = (transform.rotation * 180.0 / math.pi).round();
    final String countLabel = selectedCount == 1
        ? '1 trazo'
        : '$selectedCount trazos';
    final String statusText = transform.isIdentity
        ? countLabel
        : '$countLabel · $scalePct% · $rotDeg°';

    return Material(
      color: colors.surface.withValues(alpha: 0.95),
      elevation: 8,
      shadowColor: const Color(0x55000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Container(
              width: 1,
              height: 20,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: colors.outlineVariant.withValues(alpha: 0.7),
            ),
            _SelectionActionButton(
              buttonKey: const Key('selection_confirm_button'),
              icon: Icons.check,
              label: 'Confirmar',
              accent: colors.primary,
              onTap: onConfirm,
            ),
            if (onFlipHorizontal != null) ...<Widget>[
              const SizedBox(width: 4),
              _SelectionActionButton(
                buttonKey: const Key('selection_flip_h_button'),
                icon: Icons.flip,
                label: 'Voltear H',
                accent: transform.flipHorizontal ? colors.primary : null,
                onTap: onFlipHorizontal!,
              ),
            ],
            if (onFlipVertical != null) ...<Widget>[
              const SizedBox(width: 4),
              _SelectionActionButton(
                buttonKey: const Key('selection_flip_v_button'),
                icon: Icons.swap_vert,
                label: 'Voltear V',
                accent: transform.flipVertical ? colors.primary : null,
                onTap: onFlipVertical!,
              ),
            ],
            const SizedBox(width: 4),
            _SelectionActionButton(
              buttonKey: const Key('selection_duplicate_button'),
              icon: Icons.copy_outlined,
              label: 'Duplicar',
              onTap: onDuplicate,
            ),
            const SizedBox(width: 4),
            _SelectionActionButton(
              buttonKey: const Key('selection_delete_button'),
              icon: Icons.delete_outline,
              label: 'Eliminar',
              accent: colors.error,
              onTap: onDelete,
            ),
            const SizedBox(width: 4),
            _SelectionActionButton(
              buttonKey: const Key('selection_cancel_button'),
              icon: Icons.close,
              label: 'Cancelar',
              onTap: onCancel,
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionActionButton extends StatelessWidget {
  const _SelectionActionButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent,
  });

  final Key buttonKey;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color fg = accent ?? colors.onSurface;
    return Tooltip(
      message: label,
      child: Material(
        color: accent != null
            ? accent!.withValues(alpha: 0.16)
            : colors.surfaceContainerHighest.withValues(alpha: 0.55),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: buttonKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 4),
                Text(
                  label,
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
