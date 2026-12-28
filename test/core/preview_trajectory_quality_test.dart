import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_frame_identity.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/preview_projected_rate.dart';
import 'package:pacelens/domain/services/preview_scene_comparison.dart';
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

PreviewCalibration _calibration(VideoMetadata metadata, {
  Offset a = const Offset(10.5, 20.5), Offset b = const Offset(110.5, 20.5),
}) => PreviewCalibration.create(
  metadata: metadata, frame: trajectoryFrame(0),
  pointA: a, pointB: b,
  knownDistanceMetres: 1,
);

ManualPreviewPoint _point(VideoMetadata metadata, int time, double x,
    [double y = 20.5, List<int>? nativeTime]) =>
    ManualPreviewPoint.create(
      metadata: metadata, frame: trajectoryFrame(time, nativeTime: nativeTime),
      imagePoint: Offset(x, y), status: PreviewPointStatus.accepted,
    );

PreviewEvidencePlan _plan(List<int> times, List<double> xs, {
  List<double>? ys,
  Map<int, List<int>> nativeTimes = const {},
  Offset a = const Offset(10.5, 20.5), Offset b = const Offset(110.5, 20.5),
}) {
  final metadata = previewMetadata(localSource: mappedStamp);
  var track = const PreviewTrack.empty();
  for (var i = 0; i < times.length; i++) {
    track = track.upsert(_point(metadata, times[i], xs[i], ys?[i] ?? 20.5, nativeTimes[times[i]]));
  }
  return PreviewEvidencePlan.create(
    metadata: metadata, calibration: _calibration(metadata, a: a, b: b), track: _window(track),
  );
}

PreviewTrack _window(PreviewTrack track) => track
    .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
    .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);

VideoTimestampIndex _index(List<int> times, {Map<int, List<int>> nativeTimes = const {}}) =>
    VideoTimestampIndex.fromMap({
  'timestampsUs': [0, ...times],
  'nativeTimes': [0, ...times].map((t) => nativeTimes[t] ?? [t, 1000000]).toList(),
}, duration: const Duration(seconds: 1));

// Deterministic synthetic luma for the scene gate; not device/reference data.
int _texture(int x, int y) {
  final a = ((x + 31) * 73856093) ^ ((y + 31) * 19349663);
  final b = (a ^ (a >> 13)) * 127;
  return 30 + ((b ^ (b >> 16)) & 127);
}

PreviewLumaFrame _luma(PreviewFrameIdentity identity, int shift) {
  final rgba = ByteData(identity.width * identity.height * 4);
  for (var y = 0; y < identity.height; y++) {
    for (var x = 0; x < identity.width; x++) {
      final value = _texture(x - shift, y);
      rgba.setUint32((y * identity.width + x) * 4,
        (value << 24) | (value << 16) | (value << 8) | 255);
    }
  }
  return PreviewLumaFrame.fromRgba(identity, rgba);
}

PreviewSceneReport _scene(PreviewEvidencePlan plan, int shift) {
  final comparison = PreviewSceneComparison(plan.calibration.frameIdentity);
  for (final frame in plan.frames) {
    comparison.add(_luma(frame, frame == plan.calibration.frameIdentity ? 0 : shift));
  }
  return comparison.finish(plan.frames.length - 1);
}

Future<PreviewProjectedRate> _rate(
  PreviewEvidencePlan plan, VideoTimestampIndex index, {int? shift},
) async {
  final recheck = await const PreviewEvidenceVerifier().verify(
    plan, check: (_) async => true, shouldContinue: () => true, onProgress: (_) {},
    sceneReport: shift == null ? null : () => _scene(plan, shift),
  );
  final preparation = PreviewTrajectoryPreparation.prepare(
    plan: plan, recheck: recheck, index: index,
  );
  expect(preparation.status, PreviewTrajectoryStatus.prepared);
  return PreviewProjectedRate.inspect(data: preparation.data!, recheck: recheck);
}

void _rateTests() {
  const times = [10000, 20000, 30000, 40000, 50000];
  test('eligible linear native-time fit reports signed projected rate in either direction', () async {
    for (final xs in <List<double>>[[20, 30, 40, 50, 60], [60, 50, 40, 30, 20]]) {
      final report = await _rate(_plan(times, xs), _index(times), shift: 0);
      expect(report.status, PreviewProjectedRateStatus.available);
      expect(report.magnitudeKph, closeTo(36, 1e-9));
      expect(report.signedMetresPerSecond, closeTo(xs.last > xs.first ? 10 : -10, 1e-9));
    }
  });

  test('missing or shifted scene withholds rate even on a clean fit', () async {
    final plan = _plan(times, [20, 30, 40, 50, 60]);
    for (final shift in <int?>[null, 1]) {
      final report = await _rate(plan, _index(times), shift: shift);
      expect(report.status, PreviewProjectedRateStatus.sceneUnverified);
      expect(report.magnitudeKph, isNull);
    }
  });

  test('unreviewed indexed candidate withholds rate', () async {
    final plan = _plan(times, [20, 30, 40, 50, 60]);
    final report = await _rate(plan, _index([10000, 15000, ...times.skip(1)]), shift: 0);
    expect(report.status, PreviewProjectedRateStatus.incompleteReview);
    expect(report.signedMetresPerSecond, isNull);
  });

  test('sideways trajectory withholds rate even with stable synthetic scene', () async {
    final plan = _plan(times, [20, 30, 40, 50, 60], ys: [20, 30, 40, 50, 60]);
    final report = await _rate(plan, _index(times), shift: 0);
    expect(report.status, PreviewProjectedRateStatus.mathematicalIssues);
    expect(report.magnitudeKph, isNull);
  });
}

void main() {
  _rateTests();
  test('mapped grid resolution and retained candidate coverage are not confidence', () async {
    final plan = mappedTrajectoryPlan(previewMetadata(localSource: mappedStamp));
    final report = await _inspect(plan, mappedIndex());
    expect(report.acceptedCount, 4);
    expect(report.retainedCount, 4);
    expect(report.candidateCount, 5);
    expect(report.retainedSpanSeconds, closeTo(0.024, 1e-12));
    expect(report.longestGapSeconds, closeTo(0.008, 1e-12));
    expect(report.projectedSampleStepMetres, closeTo(0.015, 1e-12));
    expect(report.issues, [PreviewQualityIssue.tooShort, PreviewQualityIssue.sidewaysDeviation]);
    expect(report.shape!.perpendicularSpanMetres, closeTo(0.3, 1e-12));
    expect(report.shape!.fitResidualMetres, closeTo(0, 1e-12));
  });

  test('one-bin grid scenario uses exact mapped aspect and calibration direction', () async {
    final plan = mappedTrajectoryPlan(previewMetadata(localSource: mappedStamp));
    final sensitivity = (await _inspect(plan, mappedIndex())).sensitivity;
    expect(sensitivity.calibrationEdits, 81);
    expect(sensitivity.invalidCalibrationEdits, 0);
    expect(sensitivity.scaleFactors.minimum, closeTo(0.9637854731818697, 1e-12));
    expect(sensitivity.scaleFactors.maximum, closeTo(1.0388734331563416, 1e-12));
    expect(sensitivity.signedEndpointMetres!.minimum, closeTo(0.25497716894977174, 1e-12));
    expect(sensitivity.signedEndpointMetres!.maximum, closeTo(0.3467116357504216, 1e-12));
    expect(plan.track.window.start!.timestamp, const Duration(microseconds: 8000));
  });

  test('grid scenario excludes invalid mapped calibration alternatives', () async {
    final times = [10000, 20000, 30000, 40000];
    final plan = _plan(times, [20, 30, 40, 50], b: const Offset(50.5, 20.5));
    final sensitivity = (await _inspect(plan, _index(times))).sensitivity;
    expect(sensitivity.calibrationEdits, 81);
    expect(sensitivity.invalidCalibrationEdits, 27);
    expect(sensitivity.scaleFactors.maximum, closeTo(1, 1e-12));
    expect(sensitivity.signedEndpointMetres!.minimum, closeTo(0.6516853932584269, 1e-12));
    expect(sensitivity.signedEndpointMetres!.maximum, closeTo(0.8029925187032417, 1e-12));
  });

  test('grid scenario clips off-raster neighbours instead of duplicating edges', () async {
    final times = [10000, 20000];
    final plan = _plan(times, [0.5, 119.5],
      a: const Offset(0.5, 20.5), b: const Offset(100.5, 20.5));
    final sensitivity = (await _inspect(plan, _index(times))).sensitivity;
    expect(sensitivity.calibrationEdits, 54);
    expect(sensitivity.invalidCalibrationEdits, 0);
    expect(sensitivity.signedEndpointMetres!.minimum, closeTo(1.155035724772438, 1e-12));
    expect(sensitivity.signedEndpointMetres!.maximum, closeTo(1.2146128226477937, 1e-12));
  });

  test('filters far endpoint without silently moving selected window', () async {
    final times = List.generate(7, (i) => (i + 1) * 10000);
    final plan = _plan(times, [95, 20, 30, 40, 50, 60, 70],
      ys: [60.5, 20.5, 20.5, 20.5, 20.5, 20.5, 20.5]);
    final report = await _inspect(plan, _index(times));
    expect(report.excludedTimes, [const Duration(milliseconds: 10)]);
    expect(report.retainedCount, 6);
    expect(report.shape!.perpendicularSpanMetres, closeTo(0, 1e-12));
    expect(report.shape!.fitResidualMetres, closeTo(0, 1e-12));
    expect(report.retainedSpanSeconds, closeTo(0.05, 1e-12));
    expect(report.issues, contains(PreviewQualityIssue.boundaryRejected));
    expect(report.sensitivity.signedEndpointMetres, isNull);
    expect(report.sensitivity.calibrationEdits, 81);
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
    expect(report.sensitivity.signedEndpointMetres!.minimum, closeTo(-0.02203742203742203, 1e-12));
    expect(report.sensitivity.signedEndpointMetres!.maximum, closeTo(0.02203742203742203, 1e-12));
  });

  test('gap check uses retained native deltas and respects exact cap', () async {
    final atCap = [10000, 110000, 120000, 130000];
    final beyond = [10000, 110001, 120000, 130000];
    final normal = await _inspect(_plan(atCap, [20, 40, 50, 60]), _index(atCap));
    final sparse = await _inspect(_plan(beyond, [20, 40, 50, 60]), _index(beyond));
    expect(normal.issues, isNot(contains(PreviewQualityIssue.longGap)));
    expect(sparse.issues, contains(PreviewQualityIssue.longGap));
  });

  test('exact retained gap vetoes a rational over 100 ms even when displayed as 0.1', () async {
    const times = [233333, 333333, 343333, 353333];
    const nativeTimes = {
      233333: [466666667, 2000000000],
      333333: [666666666, 1999999997],
    };
    final report = await _inspect(
      _plan(times, [20, 40, 50, 60], nativeTimes: nativeTimes),
      _index(times, nativeTimes: nativeTimes),
    );
    expect(report.longestGapSeconds, 0.1);
    expect(report.issues, contains(PreviewQualityIssue.longGap));
  });

  test('exact retained span vetoes a rational below 30 ms even when displayed as 0.03', () async {
    const times = [636667, 646667, 656667, 666667];
    const nativeTimes = {
      636667: [1273333333, 2000000000],
      666667: [1333333331, 1999999997],
    };
    final report = await _inspect(
      _plan(times, [20, 30, 40, 50], nativeTimes: nativeTimes),
      _index(times, nativeTimes: nativeTimes),
    );
    expect(report.retainedSpanSeconds, 0.03);
    expect(report.issues, contains(PreviewQualityIssue.tooShort));
  });

  test('reverse direction is not itself a quality failure', () async {
    final times = [10000, 20000, 30000, 40000];
    final report = await _inspect(_plan(times, [80, 70, 60, 50]), _index(times));
    expect(report.issues, isEmpty);
    expect(report.excludedTimes, isEmpty);
    expect(report.shape!.maximumBacktrackMetres, closeTo(0, 1e-12));
    expect(report.sensitivity.signedEndpointMetres!.minimum, closeTo(-0.3276507276507276, 1e-12));
    expect(report.sensitivity.signedEndpointMetres!.maximum, closeTo(-0.27255278310940495, 1e-12));
  });

  test('retained cumulative backtrack flags both net directions', () async {
    final times = [10000, 20000, 30000, 40000, 50000];
    for (final xs in <List<double>>[[20, 50, 40, 30, 60], [80, 50, 60, 70, 40]]) {
      final report = await _inspect(_plan(times, xs), _index(times));
      expect(report.shape!.maximumBacktrackMetres, closeTo(0.2, 1e-12));
      expect(report.issues, contains(PreviewQualityIssue.directionReversal));
      expect(report.issues, contains(PreviewQualityIssue.highFitResidual));
    }
  });

  test('sample-scale backward jitter does not trigger direction warning', () async {
    final times = [10000, 20000, 30000, 40000];
    final report = await _inspect(_plan(times, [20, 30, 29, 40]), _index(times));
    expect(report.shape!.maximumBacktrackMetres, closeTo(0.01, 1e-12));
    expect(report.issues, isNot(contains(PreviewQualityIssue.directionReversal)));
  });

  test('sideways span uses aspect-corrected perpendicular offsets', () async {
    final times = [10000, 20000, 30000, 40000];
    final plan = _plan(times, [20, 30, 40, 50], ys: [20.5, 30.5, 40.5, 50.5]);
    final report = await _inspect(plan, _index(times));
    expect(report.shape!.perpendicularSpanMetres, closeTo(0.6, 1e-12));
    expect(report.shape!.fitResidualMetres, closeTo(0, 1e-12));
    expect(report.issues, contains(PreviewQualityIssue.sidewaysDeviation));
  });
}
