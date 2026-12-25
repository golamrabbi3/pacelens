import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/platform/high_speed_camera_platform.dart';
import '../../core/platform/native_recording_access.dart';
import '../../domain/entities/camera_capture_profile.dart';
import '../../domain/entities/recorded_video.dart';

enum NativeRecordingPhase { idle, permission, starting, recording, stopping, collected, discarding, error }

class NativeRecordingController extends ChangeNotifier {
  NativeRecordingController(this.platform, this.access, this.profile);

  final HighSpeedCameraPlatform platform;
  final NativeRecordingAccess access;
  final CameraCaptureProfile profile;
  NativeRecordingPhase phase = NativeRecordingPhase.idle;
  bool permissionGranted = false;
  RecordedVideo? clip;
  String? error;
  int _generation = 0;
  bool _closed = false;

  bool get canRequestPermission =>
      clip == null && (phase == NativeRecordingPhase.idle || phase == NativeRecordingPhase.error);
  bool get canStart => canRequestPermission && permissionGranted;

  Future<void> requestPermission() async {
    if (!canRequestPermission) return;
    final generation = _begin(NativeRecordingPhase.permission);
    try {
      final granted = await access.requestPermission();
      if (!_current(generation)) return;
      permissionGranted = granted;
      if (granted) {
        _setPhase(NativeRecordingPhase.idle);
      } else {
        _fail('Camera permission was not granted.');
      }
    } catch (_) {
      if (_current(generation)) _fail('Could not request camera permission.');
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
      if (_current(generation)) _fail('Native capture could not start.');
    }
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
      if (_current(generation)) _fail('Native capture could not finish.');
    }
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

  void _discardFailed() {
    error = 'Clip cleanup could not be confirmed. Retry or close.';
    _setPhase(NativeRecordingPhase.collected);
  }

  void suspend() {
    if (!const {NativeRecordingPhase.starting, NativeRecordingPhase.recording,
      NativeRecordingPhase.stopping}.contains(phase)) return;
    _generation++;
    permissionGranted = false;
    _fail('Capture interrupted. Grant permission and start again.');
    unawaited(_cancelQuietly());
  }

  int _begin(NativeRecordingPhase next) {
    final generation = ++_generation;
    error = null;
    _setPhase(next);
    return generation;
  }

  bool _current(int generation) => !_closed && generation == _generation;

  void _setPhase(NativeRecordingPhase next) {
    phase = next;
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

  Future<void> _cancelQuietly() async {
    try {
      await platform.dispose();
    } catch (_) {
      // Native Activity teardown also cancels abandoned attempts.
    }
  }

  @override
  void dispose() {
    _closed = true;
    _generation++;
    unawaited(_cancelQuietly());
    super.dispose();
  }
}
