import 'dart:async' show StreamSubscription;
import 'dart:io'
    show
        HttpRequest,
        HttpServer,
        HttpStatus,
        InternetAddress,
        InternetAddressType,
        NetworkInterface,
        WebSocket,
        WebSocketTransformer;

import 'room_code.dart';
import 'sync_message.dart';

class _RoomPeer {
  _RoomPeer({required this.peerId, required this.socket});

  final String peerId;
  final WebSocket socket;
  StreamSubscription<dynamic>? subscription;
}

/// Lightweight embedded LAN WebSocket relay server that allows one tablet
/// (e.g. Samsung Galaxy Tab) to host a local shared room while the second
/// tablet (e.g. Lenovo Tab) connects over Wi-Fi without any cloud backend.
class LocalRoomServer {
  HttpServer? _server;
  final Map<String, List<_RoomPeer>> _rooms = <String, List<_RoomPeer>>{};

  /// Whether the local relay server is currently listening.
  bool get isRunning => _server != null;

  /// Bound TCP port, or `null` if not running.
  int? get port => _server?.port;

  /// Starts listening on local IPv4 interfaces and returns the shareable
  /// `ws://<local-ip>:<port>` URL.
  Future<String> start({int preferredPort = 8765}) async {
    if (_server != null) {
      final String host = await _resolveLocalIpv4();
      return 'ws://$host:${_server!.port}';
    }

    try {
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        preferredPort,
        shared: true,
      );
    } catch (_) {
      // Fallback to an ephemeral OS-assigned port if preferredPort is in use.
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0, shared: true);
    }

    _server!.listen(_handleHttpRequest);
    final String host = await _resolveLocalIpv4();
    return 'ws://$host:${_server!.port}';
  }

  /// Stops the server and closes all active peer connections.
  Future<void> stop() async {
    for (final List<_RoomPeer> peers in _rooms.values) {
      for (final _RoomPeer peer in peers) {
        await peer.subscription?.cancel();
        try {
          await peer.socket.close();
        } catch (_) {
          // Ignore already-closed sockets during shutdown.
        }
      }
    }
    _rooms.clear();

    final HttpServer? server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response
        ..statusCode = HttpStatus.badRequest
        ..write('Trazo WebSocket endpoint requires a WebSocket upgrade.');
      await request.response.close();
      return;
    }

    final String roomCode = RoomCodeGenerator.normalize(
      request.uri.queryParameters['room'] ?? '',
    );
    final String peerId = request.uri.queryParameters['peer'] ?? 'anonymous';

    if (!RoomCodeGenerator.isValid(roomCode)) {
      request.response
        ..statusCode = HttpStatus.badRequest
        ..write('Invalid 6-character room code.');
      await request.response.close();
      return;
    }

    final WebSocket socket = await WebSocketTransformer.upgrade(request);
    final List<_RoomPeer> peers = _rooms.putIfAbsent(
      roomCode,
      () => <_RoomPeer>[],
    );

    final _RoomPeer peer = _RoomPeer(peerId: peerId, socket: socket);
    peers.add(peer);

    // Notify everyone of the updated participant count and ask existing peers
    // to send a `full_state_sync` snapshot to the newcomer.
    _broadcastPresence(
      roomCode: roomCode,
      joiningPeerId: peerId,
      requestFullSyncForExisting: peers.length > 1,
    );

    peer.subscription = socket.listen(
      (dynamic data) {
        if (data is! String) {
          return;
        }
        for (final _RoomPeer other in List<_RoomPeer>.from(peers)) {
          if (identical(other, peer)) {
            continue;
          }
          try {
            other.socket.add(data);
          } catch (_) {
            // Disconnected peer will be cleaned up in onDone/onError.
          }
        }
      },
      onDone: () => _removePeer(roomCode, peer),
      onError: (_) => _removePeer(roomCode, peer),
      cancelOnError: true,
    );
  }

  void _removePeer(String roomCode, _RoomPeer peer) {
    final List<_RoomPeer>? peers = _rooms[roomCode];
    if (peers == null) {
      return;
    }
    peers.remove(peer);
    if (peers.isEmpty) {
      _rooms.remove(roomCode);
      return;
    }
    _broadcastPresence(
      roomCode: roomCode,
      joiningPeerId: peer.peerId,
      requestFullSyncForExisting: false,
    );
  }

  void _broadcastPresence({
    required String roomCode,
    required String joiningPeerId,
    required bool requestFullSyncForExisting,
  }) {
    final List<_RoomPeer>? peers = _rooms[roomCode];
    if (peers == null) {
      return;
    }
    final int count = peers.length;
    for (final _RoomPeer peer in List<_RoomPeer>.from(peers)) {
      final bool askForSync =
          requestFullSyncForExisting && peer.peerId != joiningPeerId;
      final SyncMessage msg = SyncMessage.roomPresence(
        roomCode: roomCode,
        senderId: 'server',
        participantCount: count,
        requestFullSync: askForSync,
      );
      try {
        peer.socket.add(msg.toJsonString());
      } catch (_) {
        // Ignore broken sockets.
      }
    }
  }

  Future<String> _resolveLocalIpv4() async {
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final NetworkInterface iface in interfaces) {
        for (final InternetAddress addr in iface.addresses) {
          if (!addr.isLoopback && !addr.isLinkLocal) {
            return addr.address;
          }
        }
      }
    } catch (_) {
      // Fallback to loopback below.
    }
    return InternetAddress.loopbackIPv4.address;
  }
}
