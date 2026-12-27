import 'dart:async' show Timer;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/canvas_document.dart';
import 'canvas_repository.dart';

/// Lifecycle states of the debounced auto-save controller.
enum AutoSaveStatus { idle, pending, saving, saved, error }

/// Debounced auto-save coordinator that persists the active [CanvasDocument]
/// after a quiet period (default 2 seconds) so disk I/O never drops drawing FPS.
class AutoSaveController extends ChangeNotifier {
  /// Creates an [AutoSaveController].
  AutoSaveController({
    required this.repository,
    required this.snapshotBuilder,
    this.debounceDuration = const Duration(seconds: 2),
  });

  /// Target repository persisting snapshots.
  final CanvasRepository repository;

  /// Synchronous callback building the current [CanvasDocument] snapshot.
  final CanvasDocument Function() snapshotBuilder;

  /// Quiet period waited after the latest edit before writing to disk.
  final Duration debounceDuration;

  Timer? _debounceTimer;
  AutoSaveStatus _status = AutoSaveStatus.idle;
  DateTime? _lastSavedAt;
  bool _dirty = false;
  bool _saving = false;
  bool _saveAgainAfterCurrent = false;
  bool _disposed = false;

  /// Current auto-save status.
  AutoSaveStatus get status => _status;

  /// Timestamp of the last completed save, if any.
  DateTime? get lastSavedAt => _lastSavedAt;

  /// Whether unsaved changes are pending persistence.
  bool get hasPendingChanges => _dirty || _saving;

  /// Marks the active document dirty and resets the debounce timer.
  void scheduleSave() {
    if (_disposed) {
      return;
    }
    _dirty = true;
    _setStatus(AutoSaveStatus.pending);
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, _performSave);
  }

  /// Cancels any pending debounce timer without saving (e.g. right after
  /// loading a freshly opened document).
  void markClean() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _dirty = false;
    _saveAgainAfterCurrent = false;
    _setStatus(AutoSaveStatus.idle);
  }

  /// Immediately persists any pending edits (e.g. before switching documents).
  Future<void> flushNow() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    if (!_dirty) {
      return;
    }
    await _performSave();
  }

  Future<void> _performSave() async {
    if (_disposed || !_dirty) {
      return;
    }
    if (_saving) {
      _saveAgainAfterCurrent = true;
      return;
    }

    _saving = true;
    _dirty = false;
    _setStatus(AutoSaveStatus.saving);

    try {
      final CanvasDocument snapshot = snapshotBuilder();
      await repository.saveDocument(snapshot);
      if (!_disposed) {
        _lastSavedAt = DateTime.now().toUtc();
        _setStatus(AutoSaveStatus.saved);
      }
    } catch (_) {
      if (!_disposed) {
        _dirty = true;
        _setStatus(AutoSaveStatus.error);
      }
    } finally {
      _saving = false;
      if (_saveAgainAfterCurrent && !_disposed) {
        _saveAgainAfterCurrent = false;
        if (_dirty) {
          await _performSave();
        }
      }
    }
  }

  void _setStatus(AutoSaveStatus next) {
    if (_status == next || _disposed) {
      return;
    }
    _status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    super.dispose();
  }
}
