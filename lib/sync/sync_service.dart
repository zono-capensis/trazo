import 'package:flutter/foundation.dart' show immutable;

import 'sync_message.dart';

/// Lifecycle states of a real-time sync connection.
enum SyncConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
}

/// Snapshot of the current room connection and participant count.
@immutable
class SyncSessionInfo {
  /// Creates a [SyncSessionInfo].
  const SyncSessionInfo({
    this.connectionState = SyncConnectionState.disconnected,
    this.roomCode,
    this.serverUrl,
    this.isHost = false,
    this.participantCount = 0,
    this.maxParticipants = 2,
    this.errorMessage,
  });

  /// Initial disconnected state.
  static const SyncSessionInfo disconnected = SyncSessionInfo();

  /// Current connection lifecycle state.
  final SyncConnectionState connectionState;

  /// Active 6-character room code, if joined/hosting.
  final String? roomCode;

  /// WebSocket server URL (`ws://...` or `wss://...`) for sharing/joining.
  final String? serverUrl;

  /// Whether this device created/hosts the active room.
  final bool isHost;

  /// Number of tablets currently connected in the room.
  final int participantCount;

  /// Target room capacity for paired tablets.
  final int maxParticipants;

  /// Optional human-readable error description if a connection attempt failed.
  final String? errorMessage;

  /// Whether the transport is currently connected to a room.
  bool get isConnected => connectionState == SyncConnectionState.connected;

  /// Localized Spanish status label for the session UI.
  String get statusLabel {
    return switch (connectionState) {
      SyncConnectionState.disconnected => 'Desconectado',
      SyncConnectionState.connecting => 'Conectando...',
      SyncConnectionState.reconnecting => 'Reconectando...',
      SyncConnectionState.connected =>
        'Conectado ($participantCount/$maxParticipants)',
    };
  }

  /// Returns a copy with updated fields.
  SyncSessionInfo copyWith({
    SyncConnectionState? connectionState,
    String? roomCode,
    bool clearRoomCode = false,
    String? serverUrl,
    bool clearServerUrl = false,
    bool? isHost,
    int? participantCount,
    int? maxParticipants,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SyncSessionInfo(
      connectionState: connectionState ?? this.connectionState,
      roomCode: clearRoomCode ? null : (roomCode ?? this.roomCode),
      serverUrl: clearServerUrl ? null : (serverUrl ?? this.serverUrl),
      isHost: isHost ?? this.isHost,
      participantCount: participantCount ?? this.participantCount,
      maxParticipants: maxParticipants ?? this.maxParticipants,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is SyncSessionInfo &&
        other.connectionState == connectionState &&
        other.roomCode == roomCode &&
        other.serverUrl == serverUrl &&
        other.isHost == isHost &&
        other.participantCount == participantCount &&
        other.maxParticipants == maxParticipants &&
        other.errorMessage == errorMessage;
  }

  @override
  int get hashCode => Object.hash(
    connectionState,
    roomCode,
    serverUrl,
    isHost,
    participantCount,
    maxParticipants,
    errorMessage,
  );
}

/// Transport-agnostic real-time synchronization service interface.
///
/// Keeps the canvas and state layer decoupled from WebSockets so the transport
/// can be swapped (LAN WebSocket, cloud relay, WebRTC, or in-memory test hub)
/// without changing drawing logic.
abstract class SyncService {
  /// Stable identifier of the local participant/device.
  String get localAuthorId;

  /// Latest connection/session snapshot.
  SyncSessionInfo get sessionInfo;

  /// Broadcast stream of [SyncSessionInfo] changes.
  Stream<SyncSessionInfo> get sessionStream;

  /// Broadcast stream of incoming [SyncMessage]s from remote peers.
  Stream<SyncMessage> get incomingMessages;

  /// Creates a new shared room (generating a 6-char code when [roomCode] is
  /// omitted) and connects to it.
  Future<SyncSessionInfo> createRoom({String? roomCode, String? serverUrl});

  /// Joins an existing room using [roomCode] and [serverUrl].
  Future<SyncSessionInfo> joinRoom({
    required String roomCode,
    required String serverUrl,
  });

  /// Sends a [SyncMessage] to remote peers in the active room.
  Future<void> send(SyncMessage message);

  /// Cleanly disconnects from the current room (and stops any local server).
  Future<void> disconnect();

  /// Releases resources and closes streams.
  Future<void> dispose();
}
