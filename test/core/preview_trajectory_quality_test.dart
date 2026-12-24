import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/preview_trajectory_preparation.dart';
import 'package:pacelens/domain/services/preview_trajectory_quality.dart';

import '../fixtures/mapped_trajectory_fixture.dart';
import '../fixtures/preview_fixture.dart';

Future<PreviewTrajectoryQuality> _inspect(
  PreviewEvidencePlan plan, VideoTimestampIndex index,
) async {
  final recheck = await const PreviewEvidenceVerifier().verify(
    plan, check: (_) async => true, shouldContinue: () => true, onProgress: (_) {},
  );
  final preparation = PreviewTrajectoryPreparation.prepare(
    plan: plan, recheck: recheck, index: index,
  );
  expect(preparation.status, PreviewTrajectoryStatus.prepared);
  return PreviewTrajectoryQuality.inspect(preparation.data!);
}

PreviewCalibration _calibration(VideoMetadata metadata) => PreviewCalibration.create(
  metadata: metadata, frame: trajectoryFrame(0),
  pointA: const Offset(10.5, 20.5), pointB: const Offset(110.5, 20.5),
  knownDistanceMetres: 1,
);

ManualPreviewPoint _point(VideoMetadata metadata, int time, double x) =>
    ManualPreviewPoint.create(
      metadata: metadata, frame: trajectoryFrame(time),
      imagePoint: Offset(x, 20.5), status: PreviewPointStatus.accepted,
    );

PreviewEvidencePlan _plan(List<int> times, List<double> xs) {
  final metadata = previewMetadata(localSource: mappedStamp);
  var track = const PreviewTrack.empty();
  for (var i = 0; i < times.length; i++) {
    track = track.upsert(_point(metadata, times[i], xs[i]));
  }
  return PreviewEvidencePlan.create(
    metadata: metadata, calibration: _calibration(metadata), track: _window(track),
  );
}

PreviewTrack _window(PreviewTrack track) => track
    .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
    .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);

VideoTimestampIndex _index(List<int> times) => VideoTimestampIndex.fromMap({
  'timestampsUs': [0, ...times],
  'nativeTimes': [0, ...times].map((t) => [t, 1000000]).toList(),
}, duration: const Duration(seconds: 1));

void main() {
  test('mapped grid resolution and retained candidate coverage are not confidence', () async {
    final plan = mappedTrajectoryPlan(previewMetadata(localSource: mappedStamp));
    final report = await _inspect(plan, mappedIndex());
    expect(report.acceptedCount, 4);
    expect(report.retainedCount, 4);
    expect(report.candidateCount, 5);
    expect(report.retainedSpanSeconds, closeTo(0.024, 1e-12));
    expect(report.longestGapSeconds, closeTo(0.008, 1e-12));
    expect(report.projectedSampleStepMetres, closeTo(0.015, 1e-12));
    expect(report.issues, [PreviewQualityIssue.tooShort]);
  });

  test('filters far endpoint without silently moving selected window', () async {
    final times = List.generate(7, (i) => (i + 1) * 10000);
    final plan = _plan(times, [95, 20, 30, 40, 50, 60, 70]);
    final report = await _inspect(plan, _index(times));
    expect(report.excludedTimes, [const Duration(milliseconds: 10)]);
    expect(report.retainedCount, 6);
    expect(report.retainedSpanSeconds, closeTo(0.05, 1e-12));
    expect(report.issues, contains(PreviewQualityIssue.boundaryRejected));
    expect(plan.track.window.start!.timestamp, const Duration(milliseconds: 10));
    expect(plan.track.windowAcceptedPoints.length, 7);
  });

  test('flags short and low-count stationary projected motion', () async {
    final times = [10000, 20000];
    final report = await _inspect(_plan(times, [40, 40]), _index(times));
    expect(report.issues, containsAll([
      PreviewQualityIssue.tooFewRetained,
      PreviewQualityIssue.tooShort,
      PreviewQualityIssue.insufficientDisplacement,
    ]));
  });

  test('gap check uses retained native deltas and respects exact cap', () async {
    final atCap = [10000, 110000, 120000, 130000];
    final beyond = [10000, 110001, 120000, 130000];
    final normal = await _inspect(_plan(atCap, [20, 40, 50, 60]), _index(atCap));
    final sparse = await _inspect(_plan(beyond, [20, 40, 50, 60]), _index(beyond));
    expect(normal.issues, isNot(contains(PreviewQualityIssue.longGap)));
    expect(sparse.issues, contains(PreviewQualityIssue.longGap));
  });

  test('reverse direction is not itself a quality failure', () async {
    final times = [10000, 20000, 30000, 40000];
    final report = await _inspect(_plan(times, [80, 70, 60, 50]), _index(times));
    expect(report.issues, isEmpty);
    expect(report.excludedTimes, isEmpty);
  });
}
