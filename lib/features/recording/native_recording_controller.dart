import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/high_speed_camera_platform.dart';
import '../../core/platform/native_recording_access.dart';
import '../../core/platform/native_video_inspector.dart';
import '../../core/platform/saved_result_file_exporter.dart';
import '../../domain/entities/camera_capture_profile.dart';
import '../../domain/entities/recorded_video.dart';
import '../../domain/entities/video_inspection_result.dart';
import '../frame_preview/frame_preview_session.dart';

enum NativeRecordingPhase { idle, permission, starting, recording, stopping, collected, exporting, discarding, inspecting, previewing, retained, cleaning, cleanupRequired, restartRequired, error }

typedef NativeClipSaver = Future<SavedReportExportOutcome> Function(Uri uri);

enum _CleanupOutcome { acknowledged, retryRequired, restartRequired }

class NativeRecordingController extends ChangeNotifier {
  NativeRecordingController(this.platform, this.access, this.profile, {
    NativeRecordingStatusReader? readStatus,
    NativeClipSaver? saveClip,
  }) : _readStatus = readStatus, _saveClip = saveClip;

  final HighSpeedCameraPlatform platform;
  final NativeRecordingAccess access;
  final CameraCaptureProfile profile;
  NativeRecordingPhase phase = NativeRecordingPhase.idle;
  bool permissionGranted = false;
  RecordedVideo? clip;
  String? error;
  Uri? _retainedUri;
  bool _releasing = false;
  int _generation = 0;
  bool _closed = false;
  String? _cleanupReason;
  final NativeRecordingStatusReader? _readStatus;
  final NativeClipSaver? _saveClip;
  NativeRecordingStatus? nativeStatus;
  Timer? _statusTimer;
  bool _statusInFlight = false;

  bool get canRequestPermission =>
      !_closed && clip == null && (phase == NativeRecordingPhase.idle || phase == NativeRecordingPhase.error);
  bool get canStart => canRequestPermission && permissionGranted;

  bool get supportsClipExport =>
      _saveClip != null && const {'android', 'ios'}.contains(clip?.platform);
  bool get canExportClip =>
      !_closed && supportsClipExport && phase == NativeRecordingPhase.collected;

  Future<void> requestPermission() async {
    if (!canRequestPermission) return;
    final generation = _begin(NativeRecordingPhase.permission);
    try {
      final granted = await access.requestPermission();
      if (!_current(generation)) return;
      permissionGranted = granted;
      if (granted) _setPhase(NativeRecordingPhase.idle);
      else _fail('Camera permission was not granted.');
    } on PlatformException catch (failure) {
      if (_current(generation)) _permissionFailure(failure);
    } catch (_) {
      if (_current(generation)) _fail('Could not request camera permission.');
    }
  }

  void _permissionFailure(PlatformException failure) {
    if (failure.code == 'CLEANUP_UNCONFIRMED') {
      _requireRestart('Camera permission unavailable.');
    } else {
      _fail('Could not request camera permission.');
    }
  }

  Future<void> start() async {
    if (!canStart) return;
    final generation = _begin(NativeRecordingPhase.starting);
    try {
      await platform.initialize(profile);
      if (!_current(generation)) return;
      await platform.startRecording();
      if (_current(generation)) _setPhase(NativeRecordingPhase.recording);
    } catch (_) {
      await _recoverFailedCapture(generation, 'Native capture could not start.');
    }
  }

  /// One in-flight read at most, and only the current recording may publish.
  Future<void> refreshStatus() async {
    final reader = _readStatus;
    if (reader == null || _closed || _statusInFlight ||
        phase != NativeRecordingPhase.recording) return;
    _statusInFlight = true;
    final generation = _generation;
    try {
      _publishStatus(generation, await reader());
    } catch (_) {
      _publishStatus(generation, NativeRecordingStatus.unavailable);
    } finally {
      _statusInFlight = false;
    }
  }

  void _publishStatus(int generation, NativeRecordingStatus status) {
    if (!_current(generation) || phase != NativeRecordingPhase.recording) return;
    if (status != NativeRecordingStatus.pending) _stopStatusPolling();
    if (nativeStatus == status) return;
    nativeStatus = status;
    notifyListeners();
  }

  void _startStatusPolling() {
    if (_readStatus == null) return;
    _statusTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      unawaited(refreshStatus());
    });
  }

  void _stopStatusPolling() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  Future<void> stop() async {
    if (phase != NativeRecordingPhase.recording) return;
    final generation = _begin(NativeRecordingPhase.stopping);
    try {
      final result = await platform.stopRecording();
      if (!_current(generation)) {
        await _discardQuietly(result.uri);
        return;
      }
      clip = result;
      _setPhase(NativeRecordingPhase.collected);
    } catch (_) {
      await _recoverFailedCapture(generation, 'Native capture could not finish.');
    }
  }

  /// Stop may fail while parsing an already-collected native clip. Clean up
  /// the native lease before offering another attempt; never report success.
  Future<void> _recoverFailedCapture(int generation, String message) async {
    if (!_current(generation)) return;
    _cleanupReason = message;
    error = null;
    permissionGranted = false;
    _setPhase(NativeRecordingPhase.cleaning);
    final outcome = await _requestCleanup();
    if (_current(generation)) _completeCleanup(outcome, message);
  }

  void _completeCleanup(_CleanupOutcome outcome, String message) {
    if (outcome == _CleanupOutcome.restartRequired) {
      _requireRestart(message);
      return;
    }
    if (outcome == _CleanupOutcome.acknowledged) {
      _cleanupReason = null;
      _fail(message);
    } else {
      error = '$message Native cleanup could not be confirmed. Retry cleanup.';
      _setPhase(NativeRecordingPhase.cleanupRequired);
    }
  }

  void _requireRestart(String message) {
    permissionGranted = false;
    error = '$message Native cleanup unconfirmed. Fully restart the app.';
    _setPhase(NativeRecordingPhase.restartRequired);
  }

  Future<void> retryCleanup() async {
    if (_closed || phase != NativeRecordingPhase.cleanupRequired) return;
    await _recoverFailedCapture(++_generation, _cleanupReason ?? 'Capture failed.');
  }

  Future<SavedReportExportOutcome?> exportClip() async {
    if (!canExportClip) return null;
    final uri = clip!.uri;
    final generation = _begin(NativeRecordingPhase.exporting);
    if (!_current(generation)) return null;
    try {
      final outcome = await _saveClip!(uri);
      return _current(generation) ? outcome : null;
    } catch (failure) {
      if (_current(generation)) error = _clipExportError(failure);
      return null;
    } finally {
      if (_current(generation)) _setPhase(NativeRecordingPhase.collected);
    }
  }

  String _clipExportError(Object failure) {
    if (failure is PlatformException && failure.code == 'CLIP_EXPORT_CLEANUP_FAILED') {
      return 'Video copy outcome unconfirmed: temporary export cleanup failed. '
          'Check the destination before retrying.';
    }
    return 'Could not save video copy. The destination may be incomplete.';
  }

  Future<void> discard() async {
    if (phase != NativeRecordingPhase.collected || clip == null) return;
    final generation = _begin(NativeRecordingPhase.discarding);
    try {
      final deleted = await access.discard(clip!.uri);
      if (!_current(generation)) return;
      if (deleted) {
        clip = null;
        _setPhase(NativeRecordingPhase.idle);
      } else {
        _discardFailed();
      }
    } catch (_) {
      if (_current(generation)) _discardFailed();
    }
  }

  Future<VideoInspectionResult?> preparePreview(NativeVideoInspector inspector) async {
    if (phase != NativeRecordingPhase.collected || clip == null) return null;
    final uri = clip!.uri;
    final generation = _begin(NativeRecordingPhase.inspecting);
    try {
      final inspection = await inspector.inspect(uri);
      if (!_current(generation)) return null;
      _validatePreview(inspection, uri);
      return await _retainPreview(inspection, generation);
    } catch (_) {
      if (_current(generation)) _previewFailed();
      return null;
    }
  }

  void _validatePreview(VideoInspectionResult inspection, Uri uri) {
    final metadata = inspection.metadata;
    if (metadata.uri != uri || metadata.localSource == null ||
        metadata.width <= 0 || metadata.height <= 0 ||
        !FramePreviewSession.canPreview(metadata)) {
      throw const FormatException('Invalid local capture inspection.');
    }
  }

  Future<VideoInspectionResult?> _retainPreview(VideoInspectionResult inspection, int generation) async {
    final uri = inspection.metadata.uri;
    if (!await access.retainForPreview(uri)) throw StateError('Preview source unavailable.');
    if (!_current(generation)) {
      await _releaseQuietly(uri);
      return null;
    }
    _retainedUri = uri;
    clip = null;
    _setPhase(NativeRecordingPhase.previewing);
    return inspection;
  }

  Future<void> finishPreview() async {
    final uri = _retainedUri;
    if (uri == null || _releasing) return;
    _releasing = true;
    if (!_closed) _setPhase(NativeRecordingPhase.discarding);
    final released = await _releaseQuietly(uri);
    _releasing = false;
    if (released) _retainedUri = null;
    if (_closed) return;
    error = released ? null : 'Preview clip cleanup failed. Retry cleanup.';
    _setPhase(released ? NativeRecordingPhase.idle : NativeRecordingPhase.retained);
  }

  Future<bool> _releaseQuietly(Uri uri) async {
    try {
      return await access.releasePreview(uri);
    } catch (_) {
      return false;
    }
  }

  void _previewFailed() {
    error = 'Could not inspect or retain this clip for preview.';
    _setPhase(NativeRecordingPhase.collected);
  }

  void _discardFailed() {
    error = 'Clip cleanup could not be confirmed. Retry or close.';
    _setPhase(NativeRecordingPhase.collected);
  }

  void suspend() {
    if (!const {NativeRecordingPhase.starting, NativeRecordingPhase.recording,
      NativeRecordingPhase.stopping}.contains(phase)) return;
    unawaited(_recoverFailedCapture(++_generation,
      'Capture interrupted. Grant permission and start again.'));
  }

  int _begin(NativeRecordingPhase next) {
    final generation = ++_generation;
    error = null;
    _setPhase(next);
    return generation;
  }

  bool _current(int generation) => !_closed && generation == _generation;

  void _setPhase(NativeRecordingPhase next) {
    _stopStatusPolling();
    nativeStatus = null;
    phase = next;
    if (next == NativeRecordingPhase.recording) _startStatusPolling();
    notifyListeners();
  }

  void _fail(String message) {
    error = message;
    _setPhase(NativeRecordingPhase.error);
  }

  Future<void> _discardQuietly(Uri uri) async {
    try {
      await access.discard(uri);
    } catch (_) {
      // Native teardown and future orphan recovery are additional safeguards.
    }
  }

  Future<_CleanupOutcome> _requestCleanup() async {
    try {
      await platform.dispose();
      return _CleanupOutcome.acknowledged;
    } on PlatformException catch (failure) {
      return failure.code == 'CLEANUP_UNCONFIRMED'
          ? _CleanupOutcome.restartRequired : _CleanupOutcome.retryRequired;
    } catch (_) {
      return _CleanupOutcome.retryRequired;
    }
  }

  Future<void> _cancelQuietly() async {
    // Best-effort on route teardown; native owner cleanup remains authoritative.
    await _requestCleanup();
  }

  @override
  void dispose() {
    _closed = true;
    _generation++;
    _stopStatusPolling();
    if (phase == NativeRecordingPhase.retained) unawaited(finishPreview());
    if (phase != NativeRecordingPhase.cleaning) unawaited(_cancelQuietly());
    super.dispose();
  }
}
