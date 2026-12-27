import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart' show ChangeNotifier, immutable;
import 'package:path_provider/path_provider.dart'
    show getApplicationDocumentsDirectory;

import 'sync_message.dart';

/// A single pending outbound [SyncMessage] paired with an idempotency key.
@immutable
class QueuedSyncEntry {
  /// Creates a [QueuedSyncEntry].
  const QueuedSyncEntry({
    required this.idempotencyKey,
    required this.message,
  });

  /// Deserializes a [QueuedSyncEntry] from a JSON map.
  factory QueuedSyncEntry.fromJson(Map<String, dynamic> json) {
    return QueuedSyncEntry(
      idempotencyKey: json['idempotencyKey'] as String,
      message: SyncMessage.fromJson(
        Map<String, dynamic>.from(json['message'] as Map),
      ),
    );
  }

  /// Stable key preventing duplicate enqueues or duplicate redeliveries.
  final String idempotencyKey;

  /// Queued [SyncMessage] awaiting delivery upon reconnection.
  final SyncMessage message;

  /// Serializes this entry to JSON.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'idempotencyKey': idempotencyKey,
      'message': message.toJson(),
    };
  }
}

/// Persistence abstraction for [OfflineSyncQueue].
abstract class OfflineQueueStore {
  /// Loads all persisted queued entries in FIFO order.
  Future<List<QueuedSyncEntry>> readEntries();

  /// Persists the complete ordered list of queued entries.
  Future<void> writeEntries(List<QueuedSyncEntry> entries);
}

/// Callback supplying the directory where `offline_queue.json` is stored.
typedef OfflineQueueDirectoryProvider = Future<Directory> Function();

/// Local JSON file persistence store for [OfflineSyncQueue].
class FileOfflineQueueStore implements OfflineQueueStore {
  /// Creates a [FileOfflineQueueStore].
  FileOfflineQueueStore({OfflineQueueDirectoryProvider? directoryProvider})
    : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider;

  final OfflineQueueDirectoryProvider _directoryProvider;
  Future<void> _writeChain = Future<void>.value();

  static Future<Directory> _defaultDirectoryProvider() async {
    final Directory appDocs = await getApplicationDocumentsDirectory();
    return Directory('${appDocs.path}/trazo_projects');
  }

  Future<File> _queueFile() async {
    final Directory dir = await _directoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/offline_queue.json');
  }

  @override
  Future<List<QueuedSyncEntry>> readEntries() async {
    await _writeChain;
    final File file = await _queueFile();
    if (!await file.exists()) {
      return <QueuedSyncEntry>[];
    }
    try {
      final String raw = await file.readAsString();
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return <QueuedSyncEntry>[];
      }
      final Object? rawEntries = decoded['entries'];
      if (rawEntries is! List) {
        return <QueuedSyncEntry>[];
      }
      return rawEntries
          .map<QueuedSyncEntry>(
            (dynamic item) => QueuedSyncEntry.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList();
    } catch (_) {
      return <QueuedSyncEntry>[];
    }
  }

  @override
  Future<void> writeEntries(List<QueuedSyncEntry> entries) {
    final List<QueuedSyncEntry> snapshot = List<QueuedSyncEntry>.from(entries);
    _writeChain = _writeChain.then((_) async {
      final File file = await _queueFile();
      final String payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'entries': snapshot
            .map<Map<String, dynamic>>((QueuedSyncEntry e) => e.toJson())
            .toList(growable: false),
      });
      final File tempFile = File('${file.path}.tmp');
      await tempFile.writeAsString(payload, flush: true);
      await tempFile.rename(file.path);
    });
    return _writeChain;
  }
}

/// Fast in-memory [OfflineQueueStore] for unit and widget tests.
class InMemoryOfflineQueueStore implements OfflineQueueStore {
  List<QueuedSyncEntry> _stored = <QueuedSyncEntry>[];

  @override
  Future<List<QueuedSyncEntry>> readEntries() async {
    return List<QueuedSyncEntry>.from(_stored);
  }

  @override
  Future<void> writeEntries(List<QueuedSyncEntry> entries) async {
    _stored = List<QueuedSyncEntry>.from(entries);
  }
}

/// Persistent FIFO queue for outbound [SyncMessage]s created while offline.
///
/// Guarantees:
/// - Persists queued messages across app restarts via [OfflineQueueStore].
/// - Ignores ephemeral presence messages (`cursor_presence`, `room_presence`).
/// - Deduplicates entries using deterministic idempotency keys (e.g. stroke ID)
///   and compacts transient `stroke_start` / `stroke_points_delta` messages when
///   a complete `stroke_end` is queued for the same stroke.
/// - Dispatches pending messages strictly in FIFO order upon reconnection.
class OfflineSyncQueue extends ChangeNotifier {
  /// Creates an [OfflineSyncQueue] backed by [store].
  OfflineSyncQueue({OfflineQueueStore? store})
    : _store = store ?? InMemoryOfflineQueueStore();

  final OfflineQueueStore _store;
  final List<QueuedSyncEntry> _entries = <QueuedSyncEntry>[];
  final Set<String> _dispatchedKeys = <String>{};

  bool _loaded = false;
  bool _flushing = false;
  bool _disposed = false;

  /// Read-only FIFO list of pending queued entries.
  List<QueuedSyncEntry> get pendingEntries =>
      List<QueuedSyncEntry>.unmodifiable(_entries);

  /// Number of pending outbound messages waiting for reconnection.
  int get length => _entries.length;

  /// Whether the queue has no pending messages.
  bool get isEmpty => _entries.isEmpty;

  /// Whether the queue has at least one pending message.
  bool get isNotEmpty => _entries.isNotEmpty;

  /// Computes the default idempotency key for [message].
  static String idempotencyKeyFor(SyncMessage message) {
    return switch (message.type) {
      SyncMessageType.strokeStart =>
        'stroke_start:${message.strokePayload?.id ?? message.timestamp}',
      SyncMessageType.strokePointsDelta =>
        'stroke_delta:${message.strokeIdPayload ?? 'unknown'}:${message.timestamp}',
      SyncMessageType.strokeEnd =>
        'stroke_end:${message.strokeIdPayload ?? message.strokePayload?.id ?? message.timestamp}',
      SyncMessageType.strokeBatch =>
        'batch:${message.strokeBatchPayload?.id ?? message.timestamp}',
      SyncMessageType.fillOperation =>
        'fill:${message.fillPayload?.id ?? message.timestamp}',
      SyncMessageType.layerUpdate =>
        'layer:${message.layerActionPayload?.name ?? 'update'}:'
            '${message.layerIdPayload ?? message.layerPayload?.id ?? 'all'}:'
            '${message.timestamp}',
      SyncMessageType.undo =>
        'undo:${message.authorIdPayload ?? message.senderId}:'
            '${message.strokeIdPayload ?? message.timestamp}',
      SyncMessageType.redo =>
        'redo:${message.authorIdPayload ?? message.senderId}:'
            '${message.strokeIdPayload ?? message.timestamp}',
      SyncMessageType.fullStateSync =>
        'full_state:${message.senderId}:${message.timestamp}',
      SyncMessageType.cursorPresence =>
        'cursor:${message.senderId}:${message.timestamp}',
      SyncMessageType.roomPresence =>
        'presence:${message.senderId}:${message.timestamp}',
    };
  }

  /// Restores persisted queued entries from [OfflineQueueStore].
  Future<void> load() async {
    if (_loaded || _disposed) {
      return;
    }
    final List<QueuedSyncEntry> persisted = await _store.readEntries();
    if (_disposed) {
      return;
    }
    _loaded = true;
    if (persisted.isNotEmpty) {
      // Prepend persisted entries ahead of any entries enqueued before load finished.
      final Set<String> existingKeys = _entries
          .map<String>((QueuedSyncEntry e) => e.idempotencyKey)
          .toSet();
      final List<QueuedSyncEntry> toPrepend = persisted
          .where((QueuedSyncEntry e) => !existingKeys.contains(e.idempotencyKey))
          .toList();
      _entries.insertAll(0, toPrepend);
      _notifySafe();
    }
  }

  /// Enqueues [message] if it is durable and not already queued under the same
  /// idempotency key. Returns `true` if added.
  Future<bool> enqueue(SyncMessage message, {String? idempotencyKey}) async {
    if (_disposed) {
      return false;
    }
    // Never persist ephemeral presence frames.
    if (message.type == SyncMessageType.cursorPresence ||
        message.type == SyncMessageType.roomPresence) {
      return false;
    }

    final String key = idempotencyKey ?? idempotencyKeyFor(message);

    // Compact transient start/delta frames when a final `stroke_end` arrives
    // for the same stroke so reconnect sends a single clean idempotent stroke.
    if (message.type == SyncMessageType.strokeEnd) {
      final String? strokeId =
          message.strokeIdPayload ?? message.strokePayload?.id;
      if (strokeId != null) {
        _entries.removeWhere(
          (QueuedSyncEntry entry) =>
              (entry.message.type == SyncMessageType.strokeStart &&
                  entry.message.strokePayload?.id == strokeId) ||
              (entry.message.type == SyncMessageType.strokePointsDelta &&
                  entry.message.strokeIdPayload == strokeId),
        );
        if (message.isCancelledPayload) {
          await _store.writeEntries(_entries);
          _notifySafe();
          return false;
        }
      }
    }

    if (_entries.any((QueuedSyncEntry e) => e.idempotencyKey == key)) {
      return false;
    }

    _dispatchedKeys.remove(key);
    _entries.add(QueuedSyncEntry(idempotencyKey: key, message: message));
    await _store.writeEntries(_entries);
    _notifySafe();
    return true;
  }

  /// Flushes all pending entries in FIFO order using [sender], updating each
  /// message's `roomCode` to [roomCode] and skipping already-dispatched keys.
  ///
  /// Returns the number of messages successfully dispatched.
  Future<int> flushTo({
    required String roomCode,
    required Future<void> Function(SyncMessage message) sender,
  }) async {
    if (_disposed || _flushing || _entries.isEmpty) {
      return 0;
    }

    _flushing = true;
    int sentCount = 0;

    try {
      while (_entries.isNotEmpty && !_disposed) {
        final QueuedSyncEntry next = _entries.first;
        if (_dispatchedKeys.contains(next.idempotencyKey)) {
          _entries.removeAt(0);
          continue;
        }

        final SyncMessage outbound = next.message.roomCode == roomCode
            ? next.message
            : SyncMessage(
                type: next.message.type,
                roomCode: roomCode,
                senderId: next.message.senderId,
                timestamp: next.message.timestamp,
                payload: next.message.payload,
              );

        await sender(outbound);
        _dispatchedKeys.add(next.idempotencyKey);
        _entries.removeAt(0);
        sentCount++;
      }
    } finally {
      _flushing = false;
      await _store.writeEntries(_entries);
      _notifySafe();
    }

    return sentCount;
  }

  /// Clears all pending queued entries from memory and persistent storage.
  Future<void> clear() async {
    if (_entries.isEmpty && _dispatchedKeys.isEmpty) {
      return;
    }
    _entries.clear();
    _dispatchedKeys.clear();
    await _store.writeEntries(_entries);
    _notifySafe();
  }

  void _notifySafe() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
