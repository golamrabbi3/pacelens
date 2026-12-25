import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/high_speed_camera_platform.dart';
import 'package:pacelens/core/platform/native_recording_access.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/domain/entities/recorded_video.dart';
import 'package:pacelens/features/recording/native_recording_controller.dart';

const _profile = CameraCaptureProfile(cameraId: 'rear', width: 1280, height: 720,
    minimumFps: 120, maximumFps: 120, isHighSpeed: true, supportsStableTimestamps: false);

class _Access implements NativeRecordingAccess {
  bool granted = true;
  bool deleted = true;
  final discarded = <Uri>[];
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<bool> discard(Uri uri) async {
    discarded.add(uri);
    return deleted;
  }
}

class _Platform implements HighSpeedCameraPlatform {
  final stopReply = Completer<RecordedVideo>();
  int starts = 0;
  int disposals = 0;
  @override
  Future<List<CameraCaptureProfile>> getSupportedProfiles() async => [_profile];
  @override
  Future<void> initialize(CameraCaptureProfile profile) async {}
  @override
  Future<void> startRecording() async { starts++; }
  @override
  Future<RecordedVideo> stopRecording() => stopReply.future;
  @override
  Stream<CameraStatus> watchStatus() => const Stream.empty();
  @override
  Future<void> dispose() async { disposals++; }
}

RecordedVideo _clip() => RecordedVideo(uri: Uri.file('/cache/pacelens-capture-test.mp4'),
  width: 1280, height: 720, nominalFps: null, duration: const Duration(milliseconds: 100),
  platform: 'android', cameraProfile: _profile, motionScore: null);

void main() {
  test('denied permission blocks start; explicit grant enables it', () async {
    final platform = _Platform();
    final access = _Access()..granted = false;
    final controller = NativeRecordingController(platform, access, _profile);
    await controller.requestPermission();
    await controller.start();
    expect(platform.starts, 0);
    access.granted = true;
    await controller.requestPermission();
    await controller.start();
    expect(controller.phase, NativeRecordingPhase.recording);
    expect(platform.starts, 1);
    controller.dispose();
  });

  test('suspension drops stale stop result and discards its exact URI', () async {
    final platform = _Platform();
    final access = _Access();
    final controller = NativeRecordingController(platform, access, _profile);
    await controller.requestPermission();
    await controller.start();
    final stopping = controller.stop();
    controller.suspend();
    platform.stopReply.complete(_clip());
    await stopping;
    expect(controller.clip, isNull);
    expect(access.discarded, [_clip().uri]);
    expect(controller.phase, NativeRecordingPhase.error);
    expect(platform.disposals, 1);
    controller.dispose();
  });

  test('clip blocks start until successful discard, failed cleanup permits retry', () async {
    final platform = _Platform();
    final access = _Access()..deleted = false;
    final controller = NativeRecordingController(platform, access, _profile);
    await controller.requestPermission();
    await controller.start();
    final stopping = controller.stop();
    platform.stopReply.complete(_clip());
    await stopping;
    await controller.discard();
    expect(controller.phase, NativeRecordingPhase.collected);
    expect(controller.canStart, isFalse);
    access.deleted = true;
    await controller.discard();
    expect(controller.canStart, isTrue);
    controller.dispose();
  });
}
