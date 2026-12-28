import 'package:material_ui/material_ui.dart';

import '../models/canvas_document.dart';
import '../storage/canvas_repository.dart';

/// Modal gallery listing saved canvases from the lightweight repository index,
/// allowing the user to create, open, rename, or delete projects.
class ProjectsGalleryDialog extends StatefulWidget {
  /// Creates a [ProjectsGalleryDialog].
  const ProjectsGalleryDialog({
    super.key,
    required this.repository,
    required this.activeDocumentId,
    required this.onCreateNew,
    required this.onOpenDocument,
    required this.onDocumentRenamed,
    required this.onDocumentDeleted,
    this.onShareDocumentInRoom,
  });

  /// Repository supplying lightweight project summaries and CRUD operations.
  final CanvasRepository repository;

  /// Identifier of the currently open canvas document.
  final String activeDocumentId;

  /// Called when the user creates a new blank canvas.
  final Future<void> Function() onCreateNew;

  /// Called when the user taps a project to open it.
  final Future<void> Function(String documentId) onOpenDocument;

  /// Called after a project is successfully renamed.
  final void Function(String documentId, String newTitle) onDocumentRenamed;

  /// Called after a project is successfully deleted.
  final Future<void> Function(String documentId) onDocumentDeleted;

  /// Optional callback opening [documentId] (if needed) and sharing it in a
  /// new real-time collaborative room with `full_state_sync`.
  final Future<void> Function(String documentId)? onShareDocumentInRoom;

  @override
  State<ProjectsGalleryDialog> createState() => _ProjectsGalleryDialogState();
}

class _ProjectsGalleryDialogState extends State<ProjectsGalleryDialog> {
  List<CanvasDocumentSummary> _documents = <CanvasDocumentSummary>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshList();
  }

  Future<void> _refreshList() async {
    final List<CanvasDocumentSummary> list = await widget.repository
        .listDocuments();
    if (!mounted) {
      return;
    }
    setState(() {
      _documents = list;
      _loading = false;
    });
  }

  Future<void> _handleCreateNew() async {
    await widget.onCreateNew();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleOpen(String documentId) async {
    await widget.onOpenDocument(documentId);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleShareInRoom(String documentId) async {
    final Future<void> Function(String documentId)? callback =
        widget.onShareDocumentInRoom;
    if (callback == null) {
      return;
    }
    Navigator.of(context).pop();
    await callback(documentId);
  }

  Future<void> _handleRename(CanvasDocumentSummary summary) async {
    final String? newTitle = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _RenameProjectDialog(initialTitle: summary.title);
      },
    );

    if (newTitle == null || newTitle.isEmpty || newTitle == summary.title) {
      return;
    }
    final CanvasDocumentSummary? updated = await widget.repository
        .renameDocument(summary.id, newTitle);
    if (updated != null && mounted) {
      widget.onDocumentRenamed(summary.id, updated.title);
      await _refreshList();
    }
  }

  Future<void> _handleDelete(CanvasDocumentSummary summary) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar lienzo'),
          content: Text(
            '¿Seguro que quieres eliminar "${summary.title}"? Esta acción no se puede deshacer.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('confirm_delete_project_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    final bool deleted = await widget.repository.deleteDocument(summary.id);
    if (deleted && mounted) {
      await widget.onDocumentDeleted(summary.id);
      await _refreshList();
    }
  }

  String _formatDate(DateTime utcTime) {
    final DateTime local = utcTime.toLocal();
    final String day = local.day.toString().padLeft(2, '0');
    final String month = local.month.toString().padLeft(2, '0');
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month · $hour:$minute';
  }

  String _formatStrokeCount(int count) {
    return count == 1 ? '1 trazo' : '$count trazos';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Mis lienzos',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('create_project_button'),
                    onPressed: _handleCreateNew,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Nuevo lienzo'),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),

              // Projects list
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _documents.isEmpty
                    ? Center(
                        child: Text(
                          'Aún no hay lienzos guardados.',
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _documents.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (BuildContext context, int index) {
                          final CanvasDocumentSummary doc = _documents[index];
                          final bool isActive =
                              doc.id == widget.activeDocumentId;

                          return Material(
                            color: isActive
                                ? colors.primaryContainer.withValues(alpha: 0.5)
                                : colors.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: isActive
                                    ? colors.primary
                                    : colors.outlineVariant.withValues(
                                        alpha: 0.6,
                                      ),
                                width: isActive ? 1.5 : 1.0,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: Key('project_item_${doc.id}'),
                              onTap: () => _handleOpen(doc.id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFFFF),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: colors.outlineVariant
                                              .withValues(alpha: 0.7),
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.draw_outlined,
                                        size: 20,
                                        color: isActive
                                            ? colors.primary
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Row(
                                            children: <Widget>[
                                              Expanded(
                                                child: Text(
                                                  doc.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.onSurface,
                                                  ),
                                                ),
                                              ),
                                              if (isActive) ...<Widget>[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: colors.primary,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    'Actual',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colors.onPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${_formatStrokeCount(doc.strokeCount)} · ${_formatDate(doc.updatedAt)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: colors.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (widget.onShareDocumentInRoom != null)
                                      IconButton(
                                        key: Key('share_project_${doc.id}'),
                                        tooltip:
                                            'Compartir este lienzo en sala',
                                        iconSize: 18,
                                        onPressed: () =>
                                            _handleShareInRoom(doc.id),
                                        icon: const Icon(Icons.wifi_tethering),
                                      ),
                                    IconButton(
                                      key: Key('rename_project_${doc.id}'),
                                      tooltip: 'Renombrar',
                                      iconSize: 18,
                                      onPressed: () => _handleRename(doc),
                                      icon: const Icon(
                                        Icons.drive_file_rename_outline,
                                      ),
                                    ),
                                    IconButton(
                                      key: Key('delete_project_${doc.id}'),
                                      tooltip: 'Eliminar',
                                      iconSize: 18,
                                      onPressed: () => _handleDelete(doc),
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameProjectDialog extends StatefulWidget {
  const _RenameProjectDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameProjectDialog> createState() => _RenameProjectDialogState();
}

class _RenameProjectDialogState extends State<_RenameProjectDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Renombrar lienzo'),
      content: TextField(
        key: const Key('rename_project_input'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Título del lienzo',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (String value) {
          Navigator.of(context).pop(value.trim());
        },
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('confirm_rename_project_button'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
