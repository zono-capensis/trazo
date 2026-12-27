import 'package:flutter/widgets.dart';

import '../sync/canvas_sync_coordinator.dart';
import '../sync/sync_message.dart';

/// Non-interactive overlay rendering subtle live cursors with name & color
/// pills for remote participants moving or drawing with their stylus.
class RemoteCursorsOverlay extends StatelessWidget {
  /// Creates a [RemoteCursorsOverlay].
  const RemoteCursorsOverlay({
    super.key,
    required this.coordinator,
    required this.transformationController,
  });

  /// Sync coordinator supplying live [CursorPresence] positions.
  final CanvasSyncCoordinator coordinator;

  /// Viewport transform used to project scene-space cursors onto the screen.
  final TransformationController transformationController;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          coordinator,
          transformationController,
        ]),
        builder: (BuildContext context, _) {
          final List<CursorPresence> cursors = coordinator.remoteCursors;
          if (cursors.isEmpty) {
            return const SizedBox.shrink();
          }

          final Matrix4 matrix = transformationController.value;
          return Stack(
            clipBehavior: Clip.none,
            children: cursors
                .map<Widget>((CursorPresence cursor) {
                  final Offset screenPos = MatrixUtils.transformPoint(
                    matrix,
                    cursor.offset,
                  );
                  return Positioned(
                    key: Key('remote_cursor_${cursor.authorId}'),
                    left: screenPos.dx - 6,
                    top: screenPos.dy - 6,
                    child: _RemoteCursorIndicator(cursor: cursor),
                  );
                })
                .toList(growable: false),
          );
        },
      ),
    );
  }
}

class _RemoteCursorIndicator extends StatelessWidget {
  const _RemoteCursorIndicator({required this.cursor});

  final CursorPresence cursor;

  @override
  Widget build(BuildContext context) {
    final double dotSize = cursor.isDrawing ? 12.0 : 9.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: dotSize,
          height: dotSize,
          decoration: BoxDecoration(
            color: cursor.color,
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFFFFFFFF),
              width: 1.8,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: cursor.color.withValues(
                  alpha: cursor.isDrawing ? 0.55 : 0.25,
                ),
                blurRadius: cursor.isDrawing ? 6 : 3,
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: cursor.color.withValues(alpha: 0.90),
            borderRadius: BorderRadius.circular(10),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Text(
            cursor.displayName,
            style: const TextStyle(
              color: Color(0xFFFFFFFF),
              fontSize: 10,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ],
    );
  }
}
