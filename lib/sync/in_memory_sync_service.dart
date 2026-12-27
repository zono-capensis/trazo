import 'dart:async' show StreamController;

import 'room_code.dart';
import 'sync_message.dart';
import 'sync_service.dart';

/// In-memory loopback hub routing JSON-serialized [SyncMessage]s between
/// connected [InMemorySyncService] clients.
///
/// Exercises the exact wire JSON encoding/decoding path without real sockets,
/// ideal for deterministic multi-tablet integration tests.
class InMemorySyncHub {
  final Map<String, List<InMemorySyncService>> _rooms =
      <String, List<InMemorySyncService>>{};

  void _join(String roomCode, InMemorySyncService client) {
    final List<InMemorySyncService> peers = _rooms.putIfAbsent(
      roomCode,
      () => <InMemorySyncService>[],
    );
    if (!peers.contains(client)) {
      peers.add(client);
    }
    final int count = peers.length;
    for (final InMemorySyncService peer in List<InMemorySyncService>.from(
      peers,
    )) {
      peer._notifyParticipantCount(count);
      if (count > 1 && !identical(peer, client)) {
        final SyncMessage presence = SyncMessage.roomPresence(
          roomCode: roomCode,
          senderId: 'hub',
          participantCount: count,
          requestFullSync: true,
        );
        peer._deliverRawJson(presence.toJsonString());
      }
    }
  }

  void _leave(String roomCode, InMemorySyncService client) {
    final List<InMemorySyncService>? peers = _rooms[roomCode];
    if (peers == null) {
      return;
    }
    peers.remove(client);
    if (peers.isEmpty) {
      _rooms.remove(roomCode);
      return;
    }
    final int count = peers.length;
    for (final InMemorySyncService peer in List<InMemorySyncService>.from(
      peers,
    )) {
      peer._notifyParticipantCount(count);
    }
  }

  void _broadcast(
    String roomCode,
    InMemorySyncService sender,
    String rawJson,
  ) {
    final List<InMemorySyncService>? peers = _rooms[roomCode];
    if (peers == null) {
      return;
    }
    for (final InMemorySyncService peer in List<InMemorySyncService>.from(
      peers,
    )) {
      if (identical(peer, sender)) {
        continue;
      }
      peer._deliverRawJson(rawJson);
    }
  }
}

/// Loopback [SyncService] backed by [InMemorySyncHub].
class InMemorySyncService implements SyncService {
  /// Creates an [InMemorySyncService] attached to [hub].
  InMemorySyncService({
    required this.localAuthorId,
    required InMemorySyncHub hub,
  }) {
    _hub = hub;
  }

  @override
  final String localAuthorId;

  late final InMemorySyncHub _hub;
  final StreamController<SyncSessionInfo> _sessionController =
      StreamController<SyncSessionInfo>.broadcast();
  final StreamController<SyncMessage> _incomingController =
      StreamController<SyncMessage>.broadcast();

  SyncSessionInfo _sessionInfo = SyncSessionInfo.disconnected;
  bool _disposed = false;

  @override
  SyncSessionInfo get sessionInfo => _sessionInfo;

  @override
  Stream<SyncSessionInfo> get sessionStream => _sessionController.stream;

  @override
  Stream<SyncMessage> get incomingMessages => _incomingController.stream;

  @override
  Future<SyncSessionInfo> createRoom({
    String? roomCode,
    String? serverUrl,
  }) async {
    await disconnect();
    final String code = (roomCode != null && roomCode.trim().isNotEmpty)
        ? RoomCodeGenerator.normalize(roomCode)
        : RoomCodeGenerator.generate();
    final String url = serverUrl ?? 'ws://loopback/$code';

    _updateSession(
      SyncSessionInfo(
        connectionState: SyncConnectionState.connected,
        roomCode: code,
        serverUrl: url,
        isHost: true,
        participantCount: 1,
      ),
    );
    _hub._join(code, this);
    return _sessionInfo;
  }

  @override
  Future<SyncSessionInfo> joinRoom({
    required String roomCode,
    required String serverUrl,
  }) async {
    await disconnect();
    final String code = RoomCodeGenerator.normalize(roomCode);
    _updateSession(
      SyncSessionInfo(
        connectionState: SyncConnectionState.connected,
        roomCode: code,
        serverUrl: serverUrl,
        isHost: false,
        participantCount: 1,
      ),
    );
    _hub._join(code, this);
    return _sessionInfo;
  }

  @override
  Future<void> send(SyncMessage message) async {
    final String? roomCode = _sessionInfo.roomCode;
    if (roomCode == null || !_sessionInfo.isConnected) {
      return;
    }
    // Always round-trip through JSON string to test real wire serialization.
    _hub._broadcast(roomCode, this, message.toJsonString());
  }

  @override
  Future<void> disconnect() async {
    final String? roomCode = _sessionInfo.roomCode;
    if (roomCode != null) {
      _hub._leave(roomCode, this);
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

  void _notifyParticipantCount(int count) {
    if (_disposed || !_sessionInfo.isConnected) {
      return;
    }
    _updateSession(_sessionInfo.copyWith(participantCount: count));
  }

  void _deliverRawJson(String rawJson) {
    if (_disposed || _incomingController.isClosed) {
      return;
    }
    _incomingController.add(SyncMessage.fromJsonString(rawJson));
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
