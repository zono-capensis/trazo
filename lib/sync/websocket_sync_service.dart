import 'dart:async' show StreamController, StreamSubscription, Timer;
import 'dart:io' show WebSocket;
import 'dart:math' as math;

import 'local_room_server.dart';
import 'room_code.dart';
import 'sync_message.dart';
import 'sync_service.dart';

/// WebSocket-based implementation of [SyncService] with:
/// - 6-character room code hosting (via embedded [LocalRoomServer] or custom URL)
/// - Joining remote rooms over LAN/internet WebSocket URLs
/// - Automatic reconnection with exponential backoff on temporary Wi-Fi drops
class WebSocketSyncService implements SyncService {
  /// Creates a [WebSocketSyncService].
  WebSocketSyncService({
    required this.localAuthorId,
    this.initialReconnectDelay = const Duration(milliseconds: 500),
    this.maxReconnectDelay = const Duration(seconds: 16),
    this.maxReconnectAttempts = 10,
    LocalRoomServer? localRoomServer,
  }) : _localServer = localRoomServer ?? LocalRoomServer();

  @override
  final String localAuthorId;

  /// Initial backoff delay before the first automatic reconnection attempt.
  final Duration initialReconnectDelay;

  /// Upper bound on exponential reconnection backoff.
  final Duration maxReconnectDelay;

  /// Maximum consecutive reconnection attempts before falling back to
  /// disconnected state.
  final int maxReconnectAttempts;

  final LocalRoomServer _localServer;
  final StreamController<SyncSessionInfo> _sessionController =
      StreamController<SyncSessionInfo>.broadcast();
  final StreamController<SyncMessage> _incomingController =
      StreamController<SyncMessage>.broadcast();

  SyncSessionInfo _sessionInfo = SyncSessionInfo.disconnected;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  Timer? _reconnectTimer;

  bool _manualDisconnect = false;
  bool _disposed = false;
  int _reconnectAttempt = 0;

  @override
  SyncSessionInfo get sessionInfo => _sessionInfo;

  @override
  Stream<SyncSessionInfo> get sessionStream => _sessionController.stream;

  @override
  Stream<SyncMessage> get incomingMessages => _incomingController.stream;

  /// Computes the exponential backoff duration for a 0-based [attempt] index.
  Duration backoffDelayForAttempt(int attempt) {
    final int factor = math.pow(2, attempt.clamp(0, 10)).toInt();
    final int delayMs = initialReconnectDelay.inMilliseconds * factor;
    return Duration(
      milliseconds: math.min(delayMs, maxReconnectDelay.inMilliseconds),
    );
  }

  @override
  Future<SyncSessionInfo> createRoom({
    String? roomCode,
    String? serverUrl,
  }) async {
    await disconnect();
    _manualDisconnect = false;
    _reconnectAttempt = 0;

    final String code = (roomCode != null && roomCode.trim().isNotEmpty)
        ? RoomCodeGenerator.normalize(roomCode)
        : RoomCodeGenerator.generate();

    if (!RoomCodeGenerator.isValid(code)) {
      _updateSession(
        SyncSessionInfo.disconnected.copyWith(
          errorMessage: 'El código de sala debe tener 6 caracteres.',
        ),
      );
      return _sessionInfo;
    }

    _updateSession(
      SyncSessionInfo(
        connectionState: SyncConnectionState.connecting,
        roomCode: code,
        serverUrl: serverUrl,
        isHost: true,
        participantCount: 1,
      ),
    );

    try {
      final String effectiveUrl =
          (serverUrl != null && serverUrl.trim().isNotEmpty)
          ? serverUrl.trim()
          : await _localServer.start();

      _updateSession(
        _sessionInfo.copyWith(serverUrl: effectiveUrl, clearError: true),
      );

      await _openSocket(roomCode: code, serverUrl: effectiveUrl);
      return _sessionInfo;
    } catch (error) {
      await _localServer.stop();
      _updateSession(
        SyncSessionInfo.disconnected.copyWith(
          errorMessage: 'No se pudo iniciar la sala: $error',
        ),
      );
      return _sessionInfo;
    }
  }

  @override
  Future<SyncSessionInfo> joinRoom({
    required String roomCode,
    required String serverUrl,
  }) async {
    await disconnect();
    _manualDisconnect = false;
    _reconnectAttempt = 0;

    final String normalizedCode = RoomCodeGenerator.normalize(roomCode);
    final String trimmedUrl = serverUrl.trim();

    if (!RoomCodeGenerator.isValid(normalizedCode)) {
      _updateSession(
        SyncSessionInfo.disconnected.copyWith(
          errorMessage: 'Ingresa un código válido de 6 caracteres.',
        ),
      );
      return _sessionInfo;
    }

    if (trimmedUrl.isEmpty) {
      _updateSession(
        SyncSessionInfo.disconnected.copyWith(
          errorMessage: 'Ingresa la URL del servidor WebSocket.',
        ),
      );
      return _sessionInfo;
    }

    _updateSession(
      SyncSessionInfo(
        connectionState: SyncConnectionState.connecting,
        roomCode: normalizedCode,
        serverUrl: trimmedUrl,
        isHost: false,
        participantCount: 1,
      ),
    );

    try {
      await _openSocket(roomCode: normalizedCode, serverUrl: trimmedUrl);
      return _sessionInfo;
    } catch (error) {
      _updateSession(
        SyncSessionInfo.disconnected.copyWith(
          errorMessage: 'Error al conectar con $trimmedUrl: $error',
        ),
      );
      return _sessionInfo;
    }
  }

  Uri _buildConnectionUri({
    required String roomCode,
    required String serverUrl,
  }) {
    final String normalizedUrl =
        (serverUrl.startsWith('ws://') || serverUrl.startsWith('wss://'))
        ? serverUrl
        : 'ws://$serverUrl';
    final Uri parsed = Uri.parse(normalizedUrl);
    final Map<String, String> mergedParams = <String, String>{
      ...parsed.queryParameters,
      'room': roomCode,
      'peer': localAuthorId,
    };
    return parsed.replace(queryParameters: mergedParams);
  }

  Future<void> _openSocket({
    required String roomCode,
    required String serverUrl,
  }) async {
    final Uri uri = _buildConnectionUri(
      roomCode: roomCode,
      serverUrl: serverUrl,
    );
    final WebSocket socket = await WebSocket.connect(
      uri.toString(),
    ).timeout(const Duration(seconds: 6));
    socket.pingInterval = const Duration(seconds: 10);

    if (_disposed || _manualDisconnect) {
      await socket.close();
      return;
    }

    _socket = socket;
    _reconnectAttempt = 0;
    _updateSession(
      _sessionInfo.copyWith(
        connectionState: SyncConnectionState.connected,
        roomCode: roomCode,
        serverUrl: serverUrl,
        participantCount: math.max(1, _sessionInfo.participantCount),
        clearError: true,
      ),
    );

    _socketSubscription = socket.listen(
      _handleRawMessage,
      onDone: _handleUnexpectedClose,
      onError: (_) => _handleUnexpectedClose(),
      cancelOnError: true,
    );
  }

  void _handleRawMessage(dynamic raw) {
    if (raw is! String || _disposed) {
      return;
    }
    try {
      final SyncMessage message = SyncMessage.fromJsonString(raw);
      if (message.type == SyncMessageType.roomPresence) {
        _updateSession(
          _sessionInfo.copyWith(
            participantCount: message.participantCountPayload,
          ),
        );
      }
      if (!_incomingController.isClosed) {
        _incomingController.add(message);
      }
    } catch (_) {
      // Ignore malformed wire frames to keep session resilient.
    }
  }

  void _handleUnexpectedClose() {
    _socketSubscription?.cancel();
    _socketSubscription = null;
    _socket = null;

    if (_disposed || _manualDisconnect) {
      return;
    }

    final String? roomCode = _sessionInfo.roomCode;
    final String? serverUrl = _sessionInfo.serverUrl;
    if (roomCode == null || serverUrl == null) {
      _updateSession(SyncSessionInfo.disconnected);
      return;
    }

    if (_reconnectAttempt >= maxReconnectAttempts) {
      _updateSession(
        SyncSessionInfo.disconnected.copyWith(
          errorMessage: 'Se perdió la conexión con la sala.',
        ),
      );
      return;
    }

    final Duration delay = backoffDelayForAttempt(_reconnectAttempt);
    _reconnectAttempt++;

    _updateSession(
      _sessionInfo.copyWith(
        connectionState: SyncConnectionState.reconnecting,
        participantCount: 1,
      ),
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () async {
      if (_disposed || _manualDisconnect) {
        return;
      }
      try {
        await _openSocket(roomCode: roomCode, serverUrl: serverUrl);
      } catch (_) {
        _handleUnexpectedClose();
      }
    });
  }

  @override
  Future<void> send(SyncMessage message) async {
    final WebSocket? socket = _socket;
    if (socket == null || _sessionInfo.connectionState != SyncConnectionState.connected) {
      return;
    }
    try {
      socket.add(message.toJsonString());
    } catch (_) {
      _handleUnexpectedClose();
    }
  }

  @override
  Future<void> disconnect() async {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    await _socketSubscription?.cancel();
    _socketSubscription = null;

    final WebSocket? socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close();
      } catch (_) {
        // Ignore close errors.
      }
    }

    if (_localServer.isRunning) {
      await _localServer.stop();
    }

    if (!_disposed) {
      _updateSession(SyncSessionInfo.disconnected);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _sessionController.close();
    await _incomingController.close();
  }

  void _updateSession(SyncSessionInfo next) {
    if (_sessionInfo == next || _disposed) {
      return;
    }
    _sessionInfo = next;
    if (!_sessionController.isClosed) {
      _sessionController.add(next);
    }
  }
}
