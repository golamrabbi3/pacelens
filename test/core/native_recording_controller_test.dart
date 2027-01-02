import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/high_speed_camera_platform.dart';
import 'package:pacelens/core/platform/native_recording_access.dart';
import 'package:pacelens/core/platform/native_video_inspector.dart';
import 'package:pacelens/core/platform/saved_result_file_exporter.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_inspection_result.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/domain/entities/recorded_video.dart';
import 'package:pacelens/features/recording/native_recording_controller.dart';

const _profile = CameraCaptureProfile(cameraId: 'rear', width: 1280, height: 720,
    minimumFps: 120, maximumFps: 120, isHighSpeed: true, supportsStableTimestamps: false);

class _Access implements NativeRecordingAccess {
  bool granted = true;
  bool deleted = true;
  final discarded = <Uri>[];
  final retained = <Uri>[];
  final released = <Uri>[];
  bool retainAllowed = true;
  bool releaseAllowed = true;
  @override
  Future<bool> retainForPreview(Uri uri) async { retained.add(uri); return retainAllowed; }
  @override
  Future<bool> releasePreview(Uri uri) async { released.add(uri); return releaseAllowed; }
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
  Completer<void>? cleanupReply;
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
  Future<void> dispose() async {
    disposals++;
    await cleanupReply?.future;
  }
}

RecordedVideo _clip({String platform = 'android'}) => RecordedVideo(uri: Uri.file('/cache/pacelens-capture-test.mp4'),
  width: 1280, height: 720, nominalFps: null, duration: const Duration(milliseconds: 100),
  platform: platform, cameraProfile: _profile, motionScore: null);

class _Inspector implements NativeVideoInspector {
  _Inspector({this.stamped = true});
  final bool stamped;
  @override
  Future<VideoInspectionResult> inspect(Uri uri) async => VideoInspectionResult(
    metadata: VideoMetadata(uri: uri, width: 1280, height: 720, nominalFps: 120,
      duration: const Duration(milliseconds: 100), hasStableTimestamps: false,
      isLikelyReencoded: false, localSource: stamped ? LocalVideoStamp(
        resolvedPath: uri.path, size: 100, modifiedUs: 1, changedUs: 1) : null),
    sampledFrameCount: 2, hasMonotonicTimestamps: true,
    hasDuplicatedTimestamps: false, hasIrregularFrameSpacing: false,
    averageFrameInterval: null, warnings: const [],
  );
}

Future<NativeRecordingController> _collected(_Platform platform, _Access access, {
  NativeClipSaver? saveClip,
  String clipPlatform = 'android',
}) async {
  final controller = NativeRecordingController(platform, access, _profile, saveClip: saveClip);
  await controller.requestPermission();
  await controller.start();
  final stopping = controller.stop();
  platform.stopReply.complete(_clip(platform: clipPlatform));
  await stopping;
  return controller;
}

void main() {
  test('one export retains clip and blocks preview/discard until acknowledgement', () async {
    final platform = _Platform();
    final access = _Access();
    final reply = Completer<SavedReportExportOutcome>();
    final requested = <Uri>[];
    final controller = await _collected(platform, access, saveClip: (uri) {
      requested.add(uri);
      return reply.future;
    });
    final export = controller.exportClip();
    controller.suspend();
    expect(controller.phase, NativeRecordingPhase.exporting);
    expect(controller.canExportClip, isFalse);
    expect(await controller.exportClip(), isNull);
    await controller.discard();
    expect(await controller.preparePreview(_Inspector()), isNull);
    await controller.start();
    expect(access.discarded, isEmpty);
    expect(access.retained, isEmpty);
    expect(platform.starts, 1);
    expect(platform.disposals, 0);
    expect(requested, [_clip().uri]);
    reply.complete(SavedReportExportOutcome.saved);
    expect(await export, SavedReportExportOutcome.saved);
    expect(controller.phase, NativeRecordingPhase.collected);
    expect(controller.clip?.uri, _clip().uri);
    expect(controller.canExportClip, isTrue);
    await controller.discard();
    expect(access.discarded, [_clip().uri]);
    controller.dispose();
  });

  test('clip export cancellation and failure preserve the current clip and retry', () async {
    var attempts = 0;
    final controller = await _collected(_Platform(), _Access(), saveClip: (_) async {
      if (attempts++ == 0) throw PlatformException(code: 'WRITE_FAILED');
      return SavedReportExportOutcome.cancelled;
    });
    expect(await controller.exportClip(), isNull);
    expect(controller.error, contains('destination may be incomplete'));
    expect(controller.canExportClip, isTrue);
    expect(await controller.exportClip(), SavedReportExportOutcome.cancelled);
    expect(controller.error, isNull);
    expect(controller.clip?.uri, _clip().uri);
    expect(controller.phase, NativeRecordingPhase.collected);
    controller.dispose();
  });

  test('disposed export does not report stale success or duplicate cleanup', () async {
    final platform = _Platform();
    final reply = Completer<SavedReportExportOutcome>();
    final controller = await _collected(platform, _Access(), saveClip: (_) => reply.future);
    final exporting = controller.exportClip();
    controller.dispose();
    reply.complete(SavedReportExportOutcome.saved);
    expect(await exporting, isNull);
    expect(platform.disposals, 1);
  });

  test('iOS cleanup failure does not claim a failed or successful destination copy', () async {
    var attempts = 0;
    final controller = await _collected(_Platform(), _Access(), clipPlatform: 'ios',
      saveClip: (uri) async {
        expect(uri, _clip(platform: 'ios').uri);
        if (attempts++ == 0) throw PlatformException(code: 'CLIP_EXPORT_CLEANUP_FAILED');
        return SavedReportExportOutcome.saved;
      });
    expect(controller.canExportClip, isTrue);
    expect(await controller.exportClip(), isNull);
    expect(controller.error, contains('Check the destination before retrying'));
    expect(controller.phase, NativeRecordingPhase.collected);
    expect(controller.clip?.platform, 'ios');
    expect(controller.canExportClip, isTrue);
    expect(await controller.exportClip(), SavedReportExportOutcome.saved);
    expect(controller.error, isNull);
    controller.dispose();
  });

  test('unknown recorded platform cannot invoke an injected clip saver', () async {
    final controller = await _collected(_Platform(), _Access(), clipPlatform: 'unknown',
      saveClip: (_) async => fail('Must not export unknown platform'));
    expect(controller.supportsClipExport, isFalse);
    expect(await controller.exportClip(), isNull);
    expect(controller.phase, NativeRecordingPhase.collected);
    controller.dispose();
  });

  test('unsupported clip export cannot change collected state', () async {
    final controller = await _collected(_Platform(), _Access());
    expect(controller.supportsClipExport, isFalse);
    expect(await controller.exportClip(), isNull);
    expect(controller.phase, NativeRecordingPhase.collected);
    controller.dispose();
  });

  test('preview requires inspected stamp and retains exact clip before handoff', () async {
    final access = _Access();
    final controller = await _collected(_Platform(), access);
    expect(await controller.preparePreview(_Inspector(stamped: false)), isNull);
    expect(access.retained, isEmpty);
    final inspection = await controller.preparePreview(_Inspector());
    expect(inspection?.metadata.uri, _clip().uri);
    expect(controller.phase, NativeRecordingPhase.previewing);
    expect(controller.clip, isNull);
    expect(access.retained, [_clip().uri]);
    await controller.finishPreview();
    expect(access.released, [_clip().uri]);
    expect(controller.phase, NativeRecordingPhase.idle);
    controller.dispose();
  });

  test('failed transfer keeps collected clip; failed release can be retried', () async {
    final access = _Access()..retainAllowed = false;
    final controller = await _collected(_Platform(), access);
    expect(await controller.preparePreview(_Inspector()), isNull);
    expect(controller.clip, isNotNull);
    access.retainAllowed = true;
    await controller.preparePreview(_Inspector());
    access.releaseAllowed = false;
    await controller.finishPreview();
    expect(controller.phase, NativeRecordingPhase.retained);
    access.releaseAllowed = true;
    await controller.finishPreview();
    expect(controller.phase, NativeRecordingPhase.idle);
    controller.dispose();
  });

  test('native terminal snapshot does not collect or change recording phase', () async {
    final platform = _Platform();
    final controller = NativeRecordingController(platform, _Access(), _profile,
      readStatus: () async => NativeRecordingStatus.ready);
    await controller.requestPermission();
    await controller.start();
    await controller.refreshStatus();
    expect(controller.nativeStatus, NativeRecordingStatus.ready);
    expect(controller.phase, NativeRecordingPhase.recording);
    expect(controller.clip, isNull);
    controller.dispose();
  });

  test('status refresh has one in-flight read and ignores stopped generation', () async {
    final pending = Completer<NativeRecordingStatus>();
    final platform = _Platform();
    var reads = 0;
    final controller = NativeRecordingController(platform, _Access(), _profile,
      readStatus: () {
        reads++;
        return pending.future;
      });
    await controller.requestPermission();
    await controller.start();
    final refresh = controller.refreshStatus();
    await controller.refreshStatus();
    expect(reads, 1);
    final stopping = controller.stop();
    pending.complete(NativeRecordingStatus.ready);
    await refresh;
    expect(controller.nativeStatus, isNull);
    platform.stopReply.complete(_clip());
    await stopping;
    expect(controller.phase, NativeRecordingPhase.collected);
    controller.dispose();
  });

  test('native status failure remains unknown and stop stays available', () async {
    final controller = NativeRecordingController(_Platform(), _Access(), _profile,
      readStatus: () async => throw const FormatException('Unknown status'));
    await controller.requestPermission();
    await controller.start();
    await controller.refreshStatus();
    expect(controller.nativeStatus, NativeRecordingStatus.unavailable);
    expect(controller.phase, NativeRecordingPhase.recording);
    controller.dispose();
  });

  test('failed stop cleans native lease before enabling retry', () async {
    final platform = _Platform();
    final controller = NativeRecordingController(platform, _Access(), _profile);
    await controller.requestPermission();
    await controller.start();
    final stopping = controller.stop();
    platform.stopReply.completeError(const FormatException('Invalid recording envelope'));
    await stopping;
    expect(platform.disposals, 1);
    expect(controller.phase, NativeRecordingPhase.error);
    expect(controller.clip, isNull);
    expect(controller.canStart, isFalse);
    expect(controller.canRequestPermission, isTrue);
    controller.dispose();
  });

  test('failed cleanup blocks permission and start until explicit retry', () async {
    final platform = _Platform()..cleanupReply = Completer<void>();
    final controller = NativeRecordingController(platform, _Access(), _profile);
    await controller.requestPermission();
    await controller.start();
    final stopping = controller.stop();
    platform.stopReply.completeError(const FormatException('Bad recording'));
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, NativeRecordingPhase.cleaning);
    expect(controller.canRequestPermission, isFalse);
    platform.cleanupReply!.completeError(StateError('cleanup failed'));
    await stopping;
    expect(controller.phase, NativeRecordingPhase.cleanupRequired);
    await controller.requestPermission();
    await controller.start();
    expect(platform.starts, 1);
    platform.cleanupReply = null;
    await controller.retryCleanup();
    expect(platform.disposals, 2);
    expect(controller.phase, NativeRecordingPhase.error);
    expect(controller.canRequestPermission, isTrue);
    controller.dispose();
  });

  test('unconfirmed native cleanup requires process restart and blocks retry', () async {
    final platform = _Platform()..cleanupReply = Completer<void>();
    final controller = NativeRecordingController(platform, _Access(), _profile);
    await controller.requestPermission();
    await controller.start();
    final stopping = controller.stop();
    platform.stopReply.completeError(const FormatException('Bad recording'));
    await Future<void>.delayed(Duration.zero);
    platform.cleanupReply!.completeError(PlatformException(code: 'CLEANUP_UNCONFIRMED'));
    await stopping;
    expect(controller.phase, NativeRecordingPhase.restartRequired);
    expect(controller.canRequestPermission, isFalse);
    expect(controller.canStart, isFalse);
    await controller.retryCleanup();
    expect(platform.disposals, 1);
    controller.dispose();
  });

  test('foreground loss waits for cleanup acknowledgement before permission retry', () async {
    final platform = _Platform()..cleanupReply = Completer<void>();
    final controller = NativeRecordingController(platform, _Access(), _profile);
    await controller.requestPermission();
    await controller.start();
    controller.suspend();
    controller.suspend();
    expect(controller.phase, NativeRecordingPhase.cleaning);
    expect(platform.disposals, 1);
    expect(controller.canRequestPermission, isFalse);
    platform.cleanupReply!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, NativeRecordingPhase.error);
    expect(controller.canRequestPermission, isTrue);
    controller.dispose();
  });

  test('route disposal does not duplicate an in-flight cleanup', () async {
    final platform = _Platform()..cleanupReply = Completer<void>();
    final controller = NativeRecordingController(platform, _Access(), _profile);
    await controller.requestPermission();
    await controller.start();
    controller.suspend();
    controller.dispose();
    expect(platform.disposals, 1);
    platform.cleanupReply!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(platform.disposals, 1);
  });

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
    await Future<void>.delayed(Duration.zero);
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
