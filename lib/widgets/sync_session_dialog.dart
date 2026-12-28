import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        FilteringTextInputFormatter,
        LengthLimitingTextInputFormatter,
        TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../sync/room_code.dart';
import '../sync/sync_service.dart';

/// Floating panel / modal for creating or joining a shared real-time drawing
/// room via a 6-character code and WebSocket server URL (or embedded LAN host).
class SyncSessionPanel extends StatefulWidget {
  /// Creates a [SyncSessionPanel].
  const SyncSessionPanel({
    super.key,
    required this.sessionInfo,
    required this.displayName,
    required this.onDisplayNameChanged,
    required this.onCreateRoom,
    required this.onJoinRoom,
    required this.onDisconnect,
    this.currentDocumentTitle,
    this.currentStrokeCount = 0,
    this.onShareCurrentCanvas,
  });

  /// Current real-time session connection state.
  final SyncSessionInfo sessionInfo;

  /// Local user display name shown on remote cursors.
  final String displayName;

  /// Called when the user edits their cursor display name.
  final ValueChanged<String> onDisplayNameChanged;

  /// Called when the user taps "Crear sala" (optional external server URL).
  final Future<void> Function(String? customServerUrl) onCreateRoom;

  /// Called when the user taps "Unirse" with `(roomCode, serverUrl)`.
  final Future<void> Function(String roomCode, String serverUrl) onJoinRoom;

  /// Called when the user taps "Desconectar".
  final Future<void> Function() onDisconnect;

  /// Optional title of the currently open local canvas document.
  final String? currentDocumentTitle;

  /// Number of committed strokes in the currently open local canvas.
  final int currentStrokeCount;

  /// Optional callback converting the current local canvas into a shared room
  /// and broadcasting `full_state_sync` immediately.
  final Future<void> Function(String? customServerUrl)? onShareCurrentCanvas;

  @override
  State<SyncSessionPanel> createState() => _SyncSessionPanelState();
}

class _SyncSessionPanelState extends State<SyncSessionPanel> {
  late final TextEditingController _nameController;
  final TextEditingController _joinCodeController = TextEditingController();
  final TextEditingController _joinUrlController = TextEditingController();
  final TextEditingController _hostUrlController = TextEditingController();

  bool _busy = false;
  String? _copiedField;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.displayName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _joinCodeController.dispose();
    _joinUrlController.dispose();
    _hostUrlController.dispose();
    super.dispose();
  }

  Future<void> _copyText(String field, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    setState(() {
      _copiedField = field;
    });
  }

  Future<void> _handleCreate() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final String customUrl = _hostUrlController.text.trim();
      await widget.onCreateRoom(customUrl.isEmpty ? null : customUrl);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleShareCurrentCanvas() async {
    final Future<void> Function(String? customServerUrl)? callback =
        widget.onShareCurrentCanvas;
    if (_busy || callback == null) {
      return;
    }
    setState(() => _busy = true);
    try {
      final String customUrl = _hostUrlController.text.trim();
      await callback(customUrl.isEmpty ? null : customUrl);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleJoin() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onJoinRoom(
        RoomCodeGenerator.normalize(_joinCodeController.text),
        _joinUrlController.text.trim(),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleDisconnect() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onDisconnect();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Color _statusDotColor(SyncConnectionState state) {
    return switch (state) {
      SyncConnectionState.disconnected => const Color(0xFF94A3B8),
      SyncConnectionState.connecting ||
      SyncConnectionState.reconnecting => const Color(0xFFF59E0B),
      SyncConnectionState.connected => const Color(0xFF16A34A),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final SyncSessionInfo info = widget.sessionInfo;
    final bool isActiveSession =
        info.connectionState != SyncConnectionState.disconnected;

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
        constraints: const BoxConstraints(maxWidth: 348, maxHeight: 490),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header + status badge
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Sesión en tiempo real',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    key: const Key('sync_status_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest.withValues(
                        alpha: 0.7,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _statusDotColor(info.connectionState),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          info.statusLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (info.errorMessage != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    info.errorMessage!,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onErrorContainer,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Cursor display name field
              TextField(
                key: const Key('sync_display_name_input'),
                controller: _nameController,
                onChanged: widget.onDisplayNameChanged,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Tu nombre en el cursor',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              if (isActiveSession) ...<Widget>[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            'Código de sala',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (info.roomCode != null)
                            TextButton.icon(
                              onPressed: () =>
                                  _copyText('code', info.roomCode!),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                              ),
                              icon: Icon(
                                _copiedField == 'code'
                                    ? Icons.check
                                    : Icons.copy,
                                size: 14,
                              ),
                              label: Text(
                                _copiedField == 'code' ? 'Copiado' : 'Copiar',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        info.roomCode ?? '------',
                        key: const Key('active_room_code_text'),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3.0,
                          color: colors.primary,
                        ),
                      ),
                      if (info.serverUrl != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                info.serverUrl!,
                                key: const Key('active_server_url_text'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 15,
                              tooltip: 'Copiar URL del servidor',
                              onPressed: () =>
                                  _copyText('url', info.serverUrl!),
                              icon: Icon(
                                _copiedField == 'url'
                                    ? Icons.check
                                    : Icons.copy,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('disconnect_room_button'),
                  onPressed: _busy ? null : _handleDisconnect,
                  icon: const Icon(Icons.link_off, size: 16),
                  label: const Text('Desconectar'),
                ),
              ] else ...<Widget>[
                // Create room section
                Text(
                  'Crear sala nueva',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('host_server_url_input'),
                  controller: _hostUrlController,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Servidor local Wi-Fi (opcional: ws://...)',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (widget.onShareCurrentCanvas != null) ...<Widget>[
                  FilledButton.icon(
                    key: const Key('share_canvas_in_room_button'),
                    onPressed: _busy ? null : _handleShareCurrentCanvas,
                    icon: const Icon(Icons.cast_connected_outlined, size: 17),
                    label: Text(
                      widget.currentDocumentTitle != null
                          ? 'Compartir este lienzo en sala'
                          : 'Compartir lienzo actual en sala',
                    ),
                  ),
                  if (widget.currentDocumentTitle != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      '${widget.currentDocumentTitle} · '
                      '${widget.currentStrokeCount == 1 ? '1 trazo' : '${widget.currentStrokeCount} trazos'}',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    key: const Key('create_room_button'),
                    onPressed: _busy ? null : _handleCreate,
                    icon: const Icon(Icons.wifi_tethering, size: 17),
                    label: const Text('Crear sala'),
                  ),
                ] else
                  FilledButton.icon(
                    key: const Key('create_room_button'),
                    onPressed: _busy ? null : _handleCreate,
                    icon: const Icon(Icons.wifi_tethering, size: 17),
                    label: const Text('Crear sala'),
                  ),

                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 12),

                // Join room section
                Text(
                  'Unirse a una sala',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('join_room_code_input'),
                  controller: _joinCodeController,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.allow(RegExp('[0-9a-zA-Z]')),
                    LengthLimitingTextInputFormatter(
                      RoomCodeGenerator.codeLength,
                    ),
                  ],
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Código de sala (6 caracteres)',
                    hintText: 'EJ. K7M9PQ',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('join_server_url_input'),
                  controller: _joinUrlController,
                  keyboardType: TextInputType.url,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'URL del servidor WebSocket',
                    hintText: 'ws://192.168.1.42:8765',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  key: const Key('join_room_button'),
                  onPressed: _busy ? null : _handleJoin,
                  icon: const Icon(Icons.login, size: 17),
                  label: const Text('Unirse'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
