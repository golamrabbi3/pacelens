import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show MethodCall, MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/domain/entities/preview_appearance_review.dart';
import 'package:pacelens/domain/entities/preview_archive_plan.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/preview_scene_comparison.dart';
import 'package:pacelens/domain/services/preview_trajectory_preparation.dart';
import 'package:pacelens/domain/services/preview_validation_report.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/preview_evidence_controller.dart';
import 'package:pacelens/features/frame_preview/preview_scene_bundle_exporter.dart';
import 'package:pacelens/features/frame_preview/preview_scene_bundle_archive.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_worker.dart';

import '../fixtures/mapped_trajectory_fixture.dart';
import '../fixtures/preview_evidence_fixture.dart';
import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';
import '../fixtures/preview_scene_fixture.dart';

void _expectMappedPointGeometry(Map<String, dynamic> report) {
  final calibration = report['calibration'] as Map<String, dynamic>;
  for (final point in report['acceptedPoints'] as List<dynamic>) {
    expect(point['previewSize'], [120, 80]);
    expect(point['geometry'], calibration['geometry']);
    expect(point['geometry']['rotationDegrees'], 90);
    expect(point['geometry']['cropLTWH'], [3, 4, 80, 120]);
  }
}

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

PreviewEvidencePlan _appearancePlan(VideoMetadata metadata) {
  final base = mappedTrajectoryPlan(metadata);
  final seed = base.track.points.first;
  final target = base.track.atTimestamp(replayTime(12000))!;
  final reviewed = target.withAppearanceReview(seed: seed, target: target.frameIdentity,
    proposedPoint: target.imagePoint, evidence: const PreviewReciprocalEvidence(
      forwardCorrelation: 0.93, forwardMargin: 0.12, reverseCorrelation: 0.91,
      reverseMargin: 0.11, reverseResidualPixels: 1));
  return PreviewEvidencePlan.create(metadata: metadata, calibration: base.calibration,
    track: base.track.upsert(reviewed));
}

Future<PreviewValidationReport> _appearanceReport(FramePreviewSession frames) async {
  final plan = _appearancePlan(frames.metadata);
  final checked = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
  return PreviewValidationReport(plan: plan, recheck: checked,
    profileId: frames.profileId, trajectoryStatus: null, rate: null);
}

const _exportChannel = MethodChannel('pacelens/report_export');

void _mockArchivePicker(Future<Object?> Function(MethodCall) handler) {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_exportChannel, handler);
  addTearDown(() {
    messenger.setMockMethodCallHandler(_exportChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });
}

Future<PreviewEvidenceController> _stagedController({
  FramePreviewSession? session, bool Function()? current,
}) async {
  final parent = await Directory.systemTemp.createTemp('pacelens-transfer-test-');
  addTearDown(() => parent.delete(recursive: true));
  final frames = session ?? _mappedSession();
  addTearDown(frames.dispose);
  final controller = PreviewEvidenceController(plan: mappedTrajectoryPlan(frames.metadata),
    frames: frames, isCurrent: current ?? () => true, bundleCache: () async => parent);
  addTearDown(controller.dispose);
  await controller.start();
  await controller.stageSceneBundle();
  return controller;
}

// Inject a failure after a real fixture identity has been checked.
class _FailingRecheckSession extends FramePreviewSession {
  _FailingRecheckSession(ReplayTestSource source)
      : super(metadata: previewMetadata(), source: source);
  bool failNext = false;

  @override
  Future<PreviewEvidenceResult> verifyEvidence(
    PreviewEvidencePlan plan, {
    required bool Function() shouldContinue,
    required void Function(int) onProgress,
  }) => super.verifyEvidence(plan, shouldContinue: shouldContinue,
      onProgress: (checked) {
        onProgress(checked);
        if (!failNext) return;
        failNext = false;
        throw StateError('Injected recheck failure');
      });
}

class _PausedSceneWorker extends PreviewTrackingWorker {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<PreviewSceneComparison> compareScene(
    PreviewSceneComparison scene, PreviewLumaFrame frame,
  ) async {
    if (!started.isCompleted) started.complete();
    await release.future;
    return scene..add(frame);
  }
}

class _FailedSceneWorker extends PreviewTrackingWorker {
  @override
  Future<PreviewSceneComparison> compareScene(
    PreviewSceneComparison scene, PreviewLumaFrame frame,
  ) async => throw StateError('Synthetic worker failure');
}

String _tarText(List<int> bytes) => ascii.decode(bytes.takeWhile((value) => value != 0).toList());

Map<String, List<int>> _tarMembers(List<int> bytes) {
  final entries = <String, List<int>>{};
  var offset = 0;
  while (bytes[offset] != 0) {
    final header = bytes.sublist(offset, offset + 512);
    final checksum = int.parse(_tarText(header.sublist(148, 154)), radix: 8);
    header.fillRange(148, 156, 32);
    expect(header.fold<int>(0, (sum, value) => sum + value), checksum);
    expect(_tarText(header.sublist(257, 263)), 'ustar');
    final name = _tarText(header.sublist(0, 100));
    final size = int.parse(_tarText(header.sublist(124, 136)), radix: 8);
    entries[name] = bytes.sublist(offset + 512, offset + 512 + size);
    offset += 512 + ((size + 511) ~/ 512) * 512;
  }
  expect(bytes.sublist(offset), List.filled(1024, 0));
  return entries;
}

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
      expect(frames.canSuggestNext(track), profile.supportsSeededPreviewAssistance);
      if (!profile.supportsPreviewAssistance) {
        expect(await frames.scanMotion(shouldContinue: () => true), isNull);
        expect(source.requests, [replayTime(16000)]);
      }
      if (!profile.supportsSeededPreviewAssistance) {
        await frames.suggestNext(track, shouldContinue: () => true);
        expect(source.requests, [replayTime(16000)]);
        expect(frames.preview?.frame.identity, point.frameIdentity);
      }
    });
  }

  test('specialized seeded suggestions require a local source stamp', () async {
    final source = ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds));
    final frames = FramePreviewSession(
      metadata: previewMetadata(), source: source,
      profileId: MeasurementProfileId.cricket, timestampSource: MappedTimestampSource(),
    );
    addTearDown(frames.dispose);
    await frames.loadTimestampIndex();
    await frames.seekCandidate(replayTime(16000));
    final point = mappedTrajectoryPlan(frames.metadata).track.points
        .firstWhere((point) => point.timestamp == replayTime(16000));
    final track = const PreviewTrack.empty().upsert(point);
    expect(frames.canSuggestNext(track), isFalse);
    await frames.suggestNext(track, shouldContinue: () => true);
    expect(source.requests, [replayTime(16000)]);
    expect(frames.preview?.frame.identity, point.frameIdentity);
  });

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

  test('cancel waits for scene worker and blocks another seek', () async {
    final worker = _PausedSceneWorker();
    final source = ReplayTestSource((time) async => scenePreview(time.inMicroseconds));
    final frames = FramePreviewSession(
      metadata: previewMetadata(), source: source, trackingWorker: worker,
    );
    addTearDown(frames.dispose);
    final controller = PreviewEvidenceController(
      plan: scenePlan(frames.metadata), frames: frames, isCurrent: () => true,
    );
    addTearDown(controller.dispose);
    final pending = controller.start();
    await worker.started.future;
    expect(frames.preview, isNull);
    controller.cancel();
    await frames.seek(replayTime(8000));
    expect(frames.isBusy, isTrue);
    expect(source.requests, [replayTime(16000)]);
    worker.release.complete();
    await pending;
    expect(controller.result?.status, PreviewEvidenceStatus.interrupted);
    expect(controller.result?.scene, isNull);
    expect(controller.checked, 0);
    expect(frames.isBusy, isFalse);
  });

  test('source mutation during scene worker invalidates recheck', () async {
    final worker = _PausedSceneWorker();
    var stamp = mappedStamp;
    final source = ReplayTestSource((time) async => scenePreview(time.inMicroseconds));
    final frames = FramePreviewSession(
      metadata: previewMetadata(localSource: mappedStamp),
      source: source, trackingWorker: worker, stampReader: (_) async => stamp,
    );
    addTearDown(frames.dispose);
    final pending = frames.verifyEvidence(
      scenePlan(frames.metadata), shouldContinue: () => true, onProgress: (_) {},
    );
    await worker.started.future;
    stamp = const LocalVideoStamp(resolvedPath: '/tmp/preview.mp4',
        size: 999, modifiedUs: 10, changedUs: 10);
    worker.release.complete();
    final result = await pending;
    expect(result.status, PreviewEvidenceStatus.failed);
    expect(result.scene, isNull);
    expect(frames.isSourceInvalidated, isTrue);
    expect(source.requests, [replayTime(16000)]);
    expect(frames.preview, isNull);
  });

  test('scene worker failure cannot certify scene but exact identities still recheck', () async {
    final source = ReplayTestSource((time) async => scenePreview(time.inMicroseconds));
    final frames = FramePreviewSession(
      metadata: previewMetadata(), source: source, trackingWorker: _FailedSceneWorker(),
    );
    addTearDown(frames.dispose);
    final result = await frames.verifyEvidence(
      scenePlan(frames.metadata), shouldContinue: () => true, onProgress: (_) {},
    );
    expect(result.status, PreviewEvidenceStatus.matched);
    expect(result.scene?.status, PreviewSceneStatus.unavailable);
    expect(result.scene?.offsets, isNull);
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
    final started = Completer<void>();
    final pending = Completer<SelectedVideoFrame>();
    final source = ReplayTestSource((_) {
      started.complete();
      return pending.future;
    });
    final frames = _frames(source);
    final controller = _controller(frames);
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    final request = controller.start();
    await started.future.timeout(const Duration(seconds: 5));
    controller.cancel();
    expect(frames.isBusy, isTrue);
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
    _expectMappedPointGeometry(json);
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

  test('debug capture awaits each exact frame sink under the busy gate', () async {
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final matched = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    final saved = <SelectedVideoFrame>[];
    final success = await frames.captureEvidencePreviews(plan, matched,
      shouldContinue: () => true, write: (frame) async {
        expect(frames.isBusy, isTrue);
        await frames.seek(Duration.zero);
        expect(frame.pngBytes, trajectoryFrame(frame.timestamp.inMicroseconds).pngBytes);
        saved.add(frame);
      },
    );
    expect(success, isTrue);
    expect(saved.map((frame) => frame.identity), plan.frames);
    expect(frames.preview, isNull);
    expect(frames.isBusy, isFalse);
  });

  test('debug capture rejects stale plan and unstamped evidence before writing', () async {
    final frames = _frames(ReplayTestSource(exactEvidenceFrame));
    addTearDown(frames.dispose);
    final plan = evidencePlan(frames.metadata);
    final matched = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    Future<void> unexpected(SelectedVideoFrame _) async => fail('Unexpected PNG write');
    expect(await frames.captureEvidencePreviews(plan, matched,
      shouldContinue: () => true, write: unexpected), isFalse);
    expect(await frames.captureEvidencePreviews(evidencePlan(frames.metadata), matched,
      shouldContinue: () => true, write: unexpected), isFalse);
  });

  test('debug capture cancellation stops after the current awaited sink', () async {
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final matched = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    var current = true;
    var writes = 0;
    expect(await frames.captureEvidencePreviews(plan, matched,
      shouldContinue: () => current, write: (_) async {
        writes++;
        current = false;
      }), isFalse);
    expect(writes, 1);
    expect(frames.preview, isNull);
    expect(frames.isBusy, isFalse);
  });

  test('debug capture rejects changed identity before the sink and invalidates changed source', () async {
    var changed = false;
    var stamp = mappedStamp;
    final source = ReplayTestSource((time) async => changed
        ? trajectoryFrame(time.inMicroseconds, native: false)
        : trajectoryFrame(time.inMicroseconds));
    final frames = FramePreviewSession(metadata: previewMetadata(localSource: mappedStamp),
      source: source, stampReader: (_) async => stamp);
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final matched = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    changed = true;
    expect(await frames.captureEvidencePreviews(plan, matched,
      shouldContinue: () => true, write: (_) async => fail('Unexpected write')), isFalse);
    changed = false;
    expect(await frames.captureEvidencePreviews(plan, matched,
      shouldContinue: () => true, write: (_) async {
        stamp = const LocalVideoStamp(resolvedPath: '/tmp/preview.mp4', size: 101, modifiedUs: 2, changedUs: 2);
      }), isFalse);
    expect(frames.isSourceInvalidated, isTrue);
    expect(frames.preview, isNull);
  });

  test('debug capture propagates sink failure and releases the busy gate', () async {
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final matched = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    await expectLater(frames.captureEvidencePreviews(plan, matched,
      shouldContinue: () => true, write: (_) async => throw StateError('write failed')),
      throwsStateError);
    expect(frames.isBusy, isFalse);
    expect(frames.preview, isNull);
  });

  test('private staging writes one exact PNG per identity and the paired report', () async {
    final directory = await Directory.systemTemp.createTemp('pacelens-evidence-test-');
    addTearDown(() => directory.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final checked = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    final report = PreviewValidationReport(plan: plan, recheck: checked,
      profileId: frames.profileId, trajectoryStatus: null, rate: null);
    final bundle = await const PreviewSceneBundleExporter().stage(
      parent: directory, report: report, session: frames, shouldContinue: () => true);
    expect(await bundle.list().length, plan.frames.length + 1);
    expect(await File('${bundle.path}/report.json').readAsString(), report.toJson());
    for (final identity in plan.frames) {
      final file = File('${bundle.path}/${identity.timestamp.inMicroseconds}.png');
      expect(await file.readAsBytes(), trajectoryFrame(identity.timestamp.inMicroseconds).pngBytes);
    }
  });

  test('private staging removes an interrupted partial bundle', () async {
    final directory = await Directory.systemTemp.createTemp('pacelens-evidence-test-');
    addTearDown(() => directory.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final checked = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    final report = PreviewValidationReport(plan: plan, recheck: checked,
      profileId: frames.profileId, trajectoryStatus: null, rate: null);
    var calls = 0;
    await expectLater(const PreviewSceneBundleExporter().stage(
      parent: directory, report: report, session: frames, shouldContinue: () => ++calls < 7),
      throwsStateError);
    expect(await directory.list().isEmpty, isTrue);
  });

  test('archive includes exact report and PNG members with valid USTAR headers', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-archive-test-');
    addTearDown(() => parent.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final checked = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    final report = PreviewValidationReport(plan: plan, recheck: checked,
      profileId: frames.profileId, trajectoryStatus: null, rate: null);
    final bundle = await const PreviewSceneBundleExporter().stage(
      parent: parent, report: report, session: frames, shouldContinue: () => true);
    final file = await const PreviewSceneBundleArchive().build(
      bundle: bundle, report: report, shouldContinue: () => true);
    final members = _tarMembers(await file.readAsBytes());
    expect(members.length, plan.frames.length + 1);
    expect(members['report.json'], utf8.encode(report.toJson()));
    for (final identity in plan.frames) {
      final name = '${identity.timestamp.inMicroseconds}.png';
      expect(members[name], trajectoryFrame(identity.timestamp.inMicroseconds).pngBytes);
    }
  });

  test('opted-in appearance member is separate from rechecked count and transferred', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-appearance-');
    addTearDown(() => parent.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final report = await _appearanceReport(frames);
    final archive = PreviewArchivePlan.select(report.plan, includeAppearance: true);
    final bundle = await const PreviewSceneBundleExporter().stage(
      parent: parent, report: report, session: frames, archive: archive, shouldContinue: () => true);
    final file = await const PreviewSceneBundleArchive().build(
      bundle: bundle, report: report, archive: archive, shouldContinue: () => true);
    final members = _tarMembers(await file.readAsBytes());
    final json = jsonDecode(utf8.decode(members['report.json']!)) as Map<String, dynamic>;
    expect(json['recheckedUniquePreviews'], report.plan.frames.length);
    expect(json['archiveAppearanceFrames'].single['timestampUs'], 12000);
    expect(json['appearanceReviews'].single['targetIncludedInRecheck'], isFalse);
    expect(members['12000.png'], trajectoryFrame(12000).pngBytes);
    expect(jsonDecode(report.toJson())['archiveAppearanceFrames'], isNull);
    expect(members.length, archive.frames.length + 1);
    await expectLater(const PreviewSceneBundleArchive().build(
      bundle: bundle, report: report, shouldContinue: () => true), throwsStateError);
  });

  test('changed extra frame removes partial staging, default remains measurement only', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-appearance-');
    addTearDown(() => parent.delete(recursive: true));
    final source = ReplayTestSource((time) async =>
        trajectoryFrame(time.inMicroseconds, native: time != replayTime(12000)));
    final frames = FramePreviewSession(metadata: previewMetadata(localSource: mappedStamp),
      source: source, stampReader: (_) async => mappedStamp);
    addTearDown(frames.dispose);
    final report = await _appearanceReport(frames);
    final archive = PreviewArchivePlan.select(report.plan, includeAppearance: true);
    await expectLater(const PreviewSceneBundleExporter().stage(
      parent: parent, report: report, session: frames, archive: archive, shouldContinue: () => true),
      throwsStateError);
    expect(await parent.list().isEmpty, isTrue);
    expect(frames.preview, isNull);
    expect(frames.isBusy, isFalse);
    final bundle = await const PreviewSceneBundleExporter().stage(
      parent: parent, report: report, session: frames, shouldContinue: () => true);
    expect(await File('${bundle.path}/12000.png').exists(), isFalse);
    expect(await File('${bundle.path}/report.json').readAsString(), report.toJson());
  });

  test('archive rejects altered image and cleans incomplete transfer directory', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-archive-test-');
    addTearDown(() => parent.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final plan = mappedTrajectoryPlan(frames.metadata);
    final checked = await frames.verifyEvidence(plan, shouldContinue: () => true, onProgress: (_) {});
    final report = PreviewValidationReport(plan: plan, recheck: checked,
      profileId: frames.profileId, trajectoryStatus: null, rate: null);
    final bundle = await const PreviewSceneBundleExporter().stage(
      parent: parent, report: report, session: frames, shouldContinue: () => true);
    await File('${bundle.path}/0.png').writeAsBytes([1, 2, 3]);
    await expectLater(const PreviewSceneBundleArchive().build(
      bundle: bundle, report: report, shouldContinue: () => true), throwsStateError);
    expect(await bundle.list().length, plan.frames.length + 1);
  });

  test('controller stages only a current matched snapshot and deletes on request', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-controller-test-');
    addTearDown(() => parent.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final controller = PreviewEvidenceController(plan: mappedTrajectoryPlan(frames.metadata),
      frames: frames, isCurrent: () => true, bundleCache: () async => parent);
    addTearDown(controller.dispose);
    expect(controller.canStageSceneBundle, isFalse);
    await controller.start();
    expect(controller.canStageSceneBundle, isTrue);
    await controller.stageSceneBundle();
    expect(controller.canStageSceneBundle, isFalse);
    expect(controller.hasStagedBundle, isTrue);
    expect(await Directory(controller.stagedBundlePath!).list().length, controller.total + 1);
    await controller.discardSceneBundle();
    expect(controller.hasStagedBundle, isFalse);
    expect(await parent.list().isEmpty, isTrue);
  });

  test('controller cancel before cache lookup completes stops staging', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-controller-test-');
    addTearDown(() => parent.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    final cache = Completer<Directory>();
    final controller = PreviewEvidenceController(plan: mappedTrajectoryPlan(frames.metadata),
      frames: frames, isCurrent: () => true, bundleCache: () => cache.future);
    addTearDown(controller.dispose);
    await controller.start();
    final pending = controller.stageSceneBundle();
    expect(controller.isBundleBusy, isTrue);
    expect(controller.validationReport, isNull);
    controller.cancel();
    cache.complete(parent);
    await pending;
    expect(controller.isBundleBusy, isFalse);
    expect(controller.hasStagedBundle, isFalse);
    expect(await parent.list().isEmpty, isTrue);
  });

  test('stale snapshot hides staged path but retains delete control', () async {
    final parent = await Directory.systemTemp.createTemp('pacelens-controller-test-');
    addTearDown(() => parent.delete(recursive: true));
    final frames = _mappedSession();
    addTearDown(frames.dispose);
    var current = true;
    final controller = PreviewEvidenceController(plan: mappedTrajectoryPlan(frames.metadata),
      frames: frames, isCurrent: () => current, bundleCache: () async => parent);
    addTearDown(controller.dispose);
    await controller.start();
    await controller.stageSceneBundle();
    current = false;
    expect(controller.stagedBundlePath, isNull);
    expect(controller.hasStagedBundle, isTrue);
    await controller.discardSceneBundle();
    expect(await parent.list().isEmpty, isTrue);
  });

  test('archive handoff keeps private transfer alive until native outcome', () async {
    final opened = Completer<File>();
    final reply = Completer<bool>();
    _mockArchivePicker((call) async {
      expect(call.method, 'saveDebugPreviewArchive');
      opened.complete(File.fromUri(Uri.parse(call.arguments as String)));
      return reply.future;
    });
    final controller = await _stagedController();
    final pending = controller.saveSceneArchive();
    final archive = await opened.future.timeout(const Duration(seconds: 5));
    expect(controller.isArchiveHandedOff, isTrue);
    expect(controller.canCancelBundle, isFalse);
    controller.cancel(); // Native document picker backgrounds the activity.
    expect(await archive.exists(), isTrue);
    expect(controller.canSaveSceneArchive, isFalse);
    reply.complete(true);
    await pending;
    expect(controller.bundleMessage, 'Preview archive saved.');
    expect(await archive.parent.exists(), isFalse);
    expect(controller.canSaveSceneArchive, isTrue);
  });

  test('archive cancellation and provider failure remove transfer and allow retry', () async {
    File? archive;
    var failWrite = false;
    _mockArchivePicker((call) async {
      archive = File.fromUri(Uri.parse(call.arguments as String));
      if (failWrite) throw PlatformException(code: 'WRITE_FAILED');
      return false;
    });
    final controller = await _stagedController();
    await controller.saveSceneArchive();
    expect(controller.bundleMessage, 'Archive save cancelled.');
    expect(await archive!.parent.exists(), isFalse);
    failWrite = true;
    await controller.saveSceneArchive();
    expect(controller.bundleMessage, 'Could not save preview archive.');
    expect(await archive!.parent.exists(), isFalse);
    expect(controller.canSaveSceneArchive, isTrue);
  });

  test('changed source after staging blocks archive picker and removes transfer', () async {
    var stamp = mappedStamp;
    final frames = FramePreviewSession(metadata: previewMetadata(localSource: mappedStamp),
      source: ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds)),
      stampReader: (_) async => stamp, timestampSource: MappedTimestampSource());
    _mockArchivePicker((_) async => fail('Unexpected archive handoff'));
    final controller = await _stagedController(session: frames);
    final bundle = Directory(controller.stagedBundlePath!);
    stamp = const LocalVideoStamp(resolvedPath: '/tmp/preview.mp4', size: 101, modifiedUs: 2, changedUs: 2);
    await controller.saveSceneArchive();
    expect(frames.isSourceInvalidated, isTrue);
    expect(controller.canSaveSceneArchive, isFalse);
    expect(controller.result, isNull);
    expect(controller.canStart, isFalse);
    expect(controller.validationReport, isNull);
    expect(controller.hasStagedBundle, isTrue);
    expect(await bundle.list().length, controller.total + 1);
  });

  test('cancel during pre-handoff source check prevents picker and cleans archive', () async {
    Completer<LocalVideoStamp>? stampCheck;
    final started = Completer<void>();
    final frames = FramePreviewSession(metadata: previewMetadata(localSource: mappedStamp),
      source: ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds)),
      stampReader: (_) async {
        final pending = stampCheck;
        if (pending == null) return mappedStamp;
        started.complete();
        return pending.future;
      }, timestampSource: MappedTimestampSource());
    _mockArchivePicker((_) async => fail('Unexpected archive handoff'));
    final controller = await _stagedController(session: frames);
    final bundle = Directory(controller.stagedBundlePath!);
    stampCheck = Completer<LocalVideoStamp>();
    final saving = controller.saveSceneArchive();
    await started.future.timeout(const Duration(seconds: 5));
    expect(controller.canCancelBundle, isTrue);
    controller.cancel();
    stampCheck.complete(mappedStamp);
    await saving;
    expect(controller.bundleMessage, 'Archive preparation cancelled.');
    expect(await bundle.list().length, controller.total + 1);
    expect(controller.canSaveSceneArchive, isTrue);
  });

  test('stale review and desktop cannot initiate archive transfer', () async {
    var current = true;
    _mockArchivePicker((_) async => fail('Unexpected archive handoff'));
    final controller = await _stagedController(current: () => current);
    current = false;
    expect(controller.canSaveSceneArchive, isFalse);
    await controller.saveSceneArchive();
    current = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(controller.canSaveSceneArchive, isFalse);
    await controller.saveSceneArchive();
  });

  test('stale evidence start does not request any frames', () async {
    final source = ReplayTestSource(exactEvidenceFrame);
    final frames = _frames(source);
    final controller = _controller(frames, current: () => false);
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    await controller.start();
    expect(source.requests, isEmpty);
    expect(controller.isRunning, isFalse);
    expect(controller.checked, 0);
  });

  test('unexpected recheck failure clears prior evidence and permits retry', () async {
    final source = ReplayTestSource(exactEvidenceFrame);
    final frames = _FailingRecheckSession(source);
    addTearDown(frames.dispose);
    final controller = _controller(frames);
    addTearDown(controller.dispose);
    await controller.start();
    final report = controller.validationReport!;
    expect(controller.result?.status, PreviewEvidenceStatus.matched);
    frames.failNext = true;
    await controller.start();
    expect(controller.result?.status, PreviewEvidenceStatus.interrupted);
    expect(controller.checked, 1);
    expect(controller.recheckFailed, isTrue);
    expect(controller.isRunning, isFalse);
    expect(frames.isBusy, isFalse);
    expect(controller.trajectoryStatus, isNull);
    expect(controller.projectedRate, isNull);
    expect(controller.validationReport, isNull);
    expect(report.toJson, throwsStateError);
    expect(controller.canStart, isTrue);
    await controller.start();
    expect(controller.result?.status, PreviewEvidenceStatus.matched);
    expect(controller.recheckFailed, isFalse);
    expect(controller.validationReport, isNotNull);
    expect(source.requests, [16000, 8000, 24000, 16000, 16000, 8000, 24000].map(replayTime));
  });

  test('source invalidation withdraws a prior match and blocks retry', () async {
    var stamp = mappedStamp;
    final source = ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds));
    final frames = FramePreviewSession(metadata: previewMetadata(localSource: mappedStamp),
      source: source, stampReader: (_) async => stamp, timestampSource: MappedTimestampSource());
    addTearDown(frames.dispose);
    final controller = PreviewEvidenceController(plan: mappedTrajectoryPlan(frames.metadata),
      frames: frames, isCurrent: () => true);
    addTearDown(controller.dispose);
    await frames.loadTimestampIndex();
    await controller.start();
    expect(controller.result?.status, PreviewEvidenceStatus.matched);
    final report = controller.validationReport!;
    final before = List<Duration>.of(source.requests);
    stamp = const LocalVideoStamp(resolvedPath: '/tmp/preview.mp4', size: 101, modifiedUs: 2, changedUs: 2);
    expect(await frames.checkEvidenceSource(controller.plan), isFalse);
    expect(controller.result, isNull);
    expect(controller.trajectoryStatus, isNull);
    expect(controller.projectedRate, isNull);
    expect(controller.validationReport, isNull);
    expect(report.toJson, throwsStateError);
    expect(controller.canStart, isFalse);
    await controller.start();
    expect(source.requests, before);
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
