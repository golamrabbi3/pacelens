import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/preview_scene_comparison.dart';
import 'package:pacelens/domain/services/preview_trajectory_preparation.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/preview_evidence_controller.dart';

import '../fixtures/mapped_trajectory_fixture.dart';
import '../fixtures/preview_evidence_fixture.dart';
import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';
import '../fixtures/preview_scene_fixture.dart';

FramePreviewSession _frames(ReplayTestSource source) =>
    FramePreviewSession(metadata: previewMetadata(), source: source);

PreviewEvidenceController _controller(FramePreviewSession frames, {bool Function()? current}) =>
    PreviewEvidenceController(
      plan: evidencePlan(frames.metadata), frames: frames,
      isCurrent: current ?? () => true,
    );

FramePreviewSession _mappedSession() => FramePreviewSession(
  metadata: previewMetadata(localSource: mappedStamp),
  source: ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds)),
  stampReader: (_) async => mappedStamp,
  timestampSource: MappedTimestampSource(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final profile in MeasurementProfile.profiles) {
    test('preview assistance respects ${profile.id.name} with eligible exact samples', () async {
      final source = ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds));
      final frames = FramePreviewSession(
        metadata: previewMetadata(localSource: mappedStamp), source: source,
        profileId: profile.id, stampReader: (_) async => mappedStamp,
        timestampSource: MappedTimestampSource(),
      );
      addTearDown(frames.dispose);
      await frames.loadTimestampIndex();
      await frames.seekCandidate(replayTime(16000));
      final point = mappedTrajectoryPlan(frames.metadata).track.points
          .firstWhere((point) => point.timestamp == replayTime(16000));
      final track = const PreviewTrack.empty().upsert(point);
      expect(frames.canScanMotion, profile.supportsPreviewAssistance);
      expect(frames.canSuggestNext(track), profile.supportsPreviewAssistance);
      if (profile.supportsPreviewAssistance) return;
      expect(await frames.scanMotion(shouldContinue: () => true), isNull);
      await frames.suggestNext(track, shouldContinue: () => true);
      expect(source.requests, [replayTime(16000)]);
      expect(frames.preview?.frame.identity, point.frameIdentity);
    });
  }

  test('recheck locks the session, releases images and visits every unique identity', () async {
    final source = ReplayTestSource(exactEvidenceFrame);
    final frames = _frames(source);
    addTearDown(frames.dispose);
    final progress = <int>[];
    final result = await frames.verifyEvidence(
      evidencePlan(frames.metadata), shouldContinue: () => true,
      onProgress: (checked) {
        expect(frames.isBusy, isTrue);
        expect(frames.preview, isNull);
        progress.add(checked);
        unawaited(frames.seek(Duration.zero));
      },
    );
    expect(result.status, PreviewEvidenceStatus.matched);
    expect(result.scene?.status, PreviewSceneStatus.insufficientTexture);
    expect(source.requests, [16000, 8000, 24000].map(replayTime));
    expect(progress, [1, 2, 3]);
    expect(frames.preview, isNull);
    expect(frames.isBusy, isFalse);
  });

  test('actual decoded scene patches are compared without extra native requests', () async {
    final source = ReplayTestSource((time) async => scenePreview(time.inMicroseconds));
    final frames = _frames(source);
    addTearDown(frames.dispose);
    final result = await frames.verifyEvidence(
      scenePlan(frames.metadata), shouldContinue: () => true, onProgress: (_) {},
    );
    expect(result.scene?.status, PreviewSceneStatus.compared);
    expect(result.scene?.maximumChangedPatches, 16);
    expect(result.scene?.offsets?.coherentFrames, 0);
    expect(result.scene?.offsets?.largestShift, isNull);
    expect(result.scene?.comparedFrames, 2);
    expect(result.scene?.worstTime, replayTime(24000));
    expect(source.requests, [16000, 8000, 24000].map(replayTime));
    expect(frames.preview, isNull);
  });

  test('first changed image halts subsequent native requests', () async {
    final source = ReplayTestSource((time) async => alternatePreviewFixture(actualTimestampUs: time.inMicroseconds));
    final frames = _frames(source);
    final controller = _controller(frames);
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    await controller.start();
    expect(controller.result?.status, PreviewEvidenceStatus.failed);
    expect(controller.validationReport, isNull);
    expect(controller.result?.scene, isNull);
    expect(controller.result?.failedFrame?.timestamp, replayTime(16000));
    expect(source.requests, [replayTime(16000)]);
    expect(frames.preview, isNull);
  });

  test('cancellation during decode stops after outstanding request', () async {
    final pending = Completer<SelectedVideoFrame>();
    final source = ReplayTestSource((_) => pending.future);
    final frames = _frames(source);
    final controller = _controller(frames);
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    final request = controller.start();
    controller.cancel();
    pending.complete(previewFixture());
    await request;
    expect(controller.result?.status, PreviewEvidenceStatus.interrupted);
    expect(controller.result?.scene, isNull);
    expect(controller.checked, 0);
    expect(source.requests, [replayTime(16000)]);
    expect(frames.preview, isNull);
  });

  test('source change during recheck invalidates entire session', () async {
    const initial = LocalVideoStamp(resolvedPath: '/tmp/preview.mp4', size: 10, modifiedUs: 1, changedUs: 1);
    const changed = LocalVideoStamp(resolvedPath: '/tmp/preview.mp4', size: 11, modifiedUs: 1, changedUs: 1);
    var stamp = initial;
    final source = ReplayTestSource((time) async {
      stamp = changed;
      return exactEvidenceFrame(time);
    });
    final frames = FramePreviewSession(
      metadata: previewMetadata(localSource: initial), source: source,
      stampReader: (_) async => stamp,
    );
    addTearDown(frames.dispose);
    final controller = _controller(frames);
    addTearDown(controller.dispose);
    await controller.start();
    expect(frames.isSourceInvalidated, isTrue);
    expect(controller.result?.status, PreviewEvidenceStatus.failed);
    expect(source.requests, [replayTime(16000)]);
    expect(frames.preview, isNull);
  });

  test('disposal during native request cannot continue or retain imagery', () async {
    final pending = Completer<SelectedVideoFrame>();
    final source = ReplayTestSource((_) => pending.future);
    final frames = _frames(source);
    final controller = _controller(frames);
    final request = controller.start();
    controller.dispose();
    frames.dispose();
    pending.complete(previewFixture());
    await request;
    expect(frames.preview, isNull);
    expect(source.requests.length, lessThanOrEqualTo(1));
  });

  test('exact recheck prepares mapped inputs only for the current session snapshot', () async {
    var current = true;
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    await frames.loadTimestampIndex();
    final controller = PreviewEvidenceController(
      plan: mappedTrajectoryPlan(frames.metadata), frames: frames, isCurrent: () => current,
    );
    addTearDown(controller.dispose);
    await controller.start();
    expect(controller.trajectoryStatus, PreviewTrajectoryStatus.prepared);
    expect(controller.quality?.retainedCount, 4);
    expect(controller.quality?.candidateCount, 5);
    final report = controller.validationReport!;
    final json = jsonDecode(report.toJson()) as Map<String, dynamic>;
    expect(json['reportType'], 'debugPreviewValidation');
    expect(json['physicalValidation'], isFalse);
    expect(json['profile'], 'automatic');
    expect(json['calibration']['nativePts'], ['0', 1000000]);
    expect(json['acceptedPoints'], hasLength(4));
    expect(json['trajectory']['rateStatus'], 'incompleteReview');
    expect(json['trajectory']['debugProjectedKph'], isNull);
    expect(report.toJson(), isNot(contains('/tmp/preview.mp4')));
    expect(frames.preview, isNull);
    current = false;
    expect(controller.trajectoryStatus, isNull);
    expect(controller.quality, isNull);
    expect(controller.validationReport, isNull);
    expect(report.toJson, throwsStateError);
  });

  test('changed snapshot hides an earlier match result', () async {
    var current = true;
    final frames = _frames(ReplayTestSource(exactEvidenceFrame));
    final controller = _controller(frames, current: () => current);
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    await controller.start();
    expect(controller.result?.status, PreviewEvidenceStatus.matched);
    current = false;
    expect(controller.result, isNull);
  });
}
