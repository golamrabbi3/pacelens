import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/preview_trajectory_preparation.dart';

import '../fixtures/mapped_trajectory_fixture.dart';
import '../fixtures/preview_fixture.dart';

Future<PreviewEvidenceResult> _recheck(PreviewEvidencePlan plan, {bool matched = true}) =>
    const PreviewEvidenceVerifier().verify(
      plan, check: (_) async => matched, shouldContinue: () => true,
      onProgress: (_) {},
    );

PreviewEvidencePlan _plan({TrajectoryFrameFactory frame = trajectoryFrame}) =>
    mappedTrajectoryPlan(previewMetadata(localSource: mappedStamp), frame: frame);

Future<PreviewTrajectoryPreparation> _prepare(
  PreviewEvidencePlan plan, VideoTimestampIndex? index,
) async => PreviewTrajectoryPreparation.prepare(
  plan: plan, recheck: await _recheck(plan), index: index,
);

void main() {
  test('maps rotated cropped non-square samples for both calibration and accepted points', () async {
    final plan = _plan();
    final prepared = await _prepare(plan, mappedIndex());
    expect(prepared.status, PreviewTrajectoryStatus.prepared);
    final data = prepared.data!;
    expect(data.plan, same(plan));
    expect(data.calibration.pointA, const Offset(46, 103));
    expect(data.calibration.pointB, const Offset(126, 23));
    expect(data.calibration.knownDistanceMetres, 0.8);
    expect(data.trajectory.seconds, [0, 0.008, 0.016, 0.024]);
    for (var i = 0; i < 4; i++) {
      expect(data.trajectory.metres[i], closeTo(i * 0.1, 1e-12));
    }
    expect(data.trajectory.sidewaysResidualMetres, closeTo(0.15, 1e-12));
  });

  test('a claimed match, failed recheck or different immutable plan cannot prepare', () async {
    final plan = _plan();
    for (final recheck in [
      const PreviewEvidenceResult(PreviewEvidenceStatus.matched, 5),
      await _recheck(plan, matched: false),
      await _recheck(_plan()),
    ]) {
      final prepared = PreviewTrajectoryPreparation.prepare(
        plan: plan, recheck: recheck, index: mappedIndex(),
      );
      expect(prepared.status, PreviewTrajectoryStatus.recheckRequired);
      expect(prepared.data, isNull);
    }
  });

  test('source stamp and timestamp index are required', () async {
    final noStamp = mappedTrajectoryPlan(previewMetadata());
    expect((await _prepare(noStamp, mappedIndex())).status, PreviewTrajectoryStatus.sourceStampRequired);
    expect((await _prepare(_plan(), null)).status, PreviewTrajectoryStatus.timestampIndexRequired);
  });

  test('calibration and every accepted point must have matching rational candidates', () async {
    for (final index in [
      mappedIndex(calibration: false),
      mappedIndex(mismatch: true),
      mappedIndex(native: false),
    ]) {
      final prepared = await _prepare(_plan(), index);
      expect(prepared.status, PreviewTrajectoryStatus.nativeTimeMismatch);
      expect(prepared.data, isNull);
    }
    final missing = _plan(frame: (t) => trajectoryFrame(t, native: t != 16000));
    expect((await _prepare(missing, mappedIndex())).status, PreviewTrajectoryStatus.nativeTimeMismatch);
  });

  test('missing or conflicting reported geometry cannot silently use raw preview pixels', () async {
    for (final frame in <TrajectoryFrameFactory>[
      (t) => trajectoryFrame(t, mapped: false),
      (t) => trajectoryFrame(t, aspect: false),
      (t) => trajectoryFrame(t, conflict: true),
    ]) {
      final prepared = await _prepare(_plan(frame: frame), mappedIndex());
      expect(prepared.status, PreviewTrajectoryStatus.unsupportedGeometry);
      expect(prepared.data, isNull);
    }
  });

  test('right-edge calibration coordinate has no discrete luma sample', () async {
    final plan = mappedTrajectoryPlan(
      previewMetadata(localSource: mappedStamp), end: const Offset(120, 60),
    );
    final prepared = await _prepare(plan, mappedIndex());
    expect(prepared.status, PreviewTrajectoryStatus.invalidMappedCoordinates);
    expect(prepared.data, isNull);
  });
}
