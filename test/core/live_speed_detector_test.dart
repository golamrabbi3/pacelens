import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/services/live_speed_detector.dart';
import 'package:pacelens/domain/services/live_motion_tracker.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';

void main() {
  test('interpolates both guide crossings for a 144 km/h delivery', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    _sample(detector, 0.43, 50);
    _sample(detector, 0.66, 100);
    final result = _sample(detector, 0.89, 150);
    expect(result.state, LiveSpeedDetectionState.complete);
    expect(result.elapsed, const Duration(milliseconds: 100));
    expect(result.speedKph, closeTo(144, 0.001));
  });

  test('snapshots only observations bracketing the completed crossing', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.10, 0, coverage: 0.6);
    _sample(detector, 0.20, 20, coverage: 0.02);
    _sample(detector, 0.43, 50, coverage: 0.03);
    _sample(detector, 0.66, 100, coverage: 0.04);
    final result = _sample(detector, 0.89, 140, coverage: 0.05);
    final evidence = result.measurement!;
    expect(evidence.elapsed, result.elapsed);
    expect(evidence.speedKph, result.speedKph);
    _expectCrossingEvidence(evidence);
  });

  test('crossing resets discard evidence and completed snapshots are immutable', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0, coverage: 0.6);
    _sample(detector, 0.40, 50, coverage: 0.4);
    expect(detector.observeNoMotion(const Duration(milliseconds: 60)).measurement, isNull);
    _sample(detector, 0.80, 100, distance: 5);
    _sample(detector, 0.57, 120, distance: 5);
    final evidence = _sample(detector, 0.11, 150, distance: 5).measurement!;
    expect(evidence.observationCount, 3);
    expect(evidence.direction, LiveSpeedDirection.rightToLeft);
    expect(evidence.distanceMetres, 5);
    expect(evidence.peakCoverage, 0.02);
    _sample(detector, 0.20, 200, distance: 9);
    expect(evidence.distanceMetres, 5);
  });

  test('rejects a timing source change rather than joining different clocks', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    _sample(detector, 0.40, 50);
    final result = _sample(detector, 0.60, 100, source: FrameTimestampSource.sensorCapture);
    expect(result.state, LiveSpeedDetectionState.invalidMotion);
    expect(result.measurement, isNull);
  });

  test('unspecified timing source is not assumed to be sensor timing', () {
    final detector = LiveSpeedDetector();
    for (final (x, milliseconds) in [(0.20, 0), (0.43, 50)]) {
      detector.observeMotion(normalizedX: x, coverage: 0.02,
        timestamp: Duration(milliseconds: milliseconds), distanceMetres: 4);
    }
    final result = detector.observeMotion(normalizedX: 0.85, coverage: 0.02,
      timestamp: const Duration(milliseconds: 100), distanceMetres: 4);
    expect(result.measurement?.timingSource, FrameTimestampSource.unknown);
  });

  test('uses the same centroid crossing logic in reverse', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.80, 0);
    _sample(detector, 0.57, 50);
    _sample(detector, 0.34, 100);
    final result = _sample(detector, 0.11, 150);
    expect(result.direction, LiveSpeedDirection.rightToLeft);
    expect(result.speedKph, closeTo(144, 0.001));
  });

  test('rejects a one-frame jump across both guides', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    final result = _sample(detector, 0.80, 50);
    expect(result.state, LiveSpeedDetectionState.invalidMotion);
    expect(result.speedKph, isNull);
    expect(result.measurement, isNull);
  });

  test('does not measure a track first observed inside the zone', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.35, 0);
    _sample(detector, 0.55, 50);
    expect(_sample(detector, 0.85, 100).speedKph, isNull);
  });

  test('reset after missing motion cannot join unrelated tracks', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    _sample(detector, 0.40, 50);
    detector.observeNoMotion(const Duration(milliseconds: 60));
    expect(_sample(detector, 0.80, 100).speedKph, isNull);
  });

  test('ambiguity or missing candidate clears an in-progress crossing', () {
    for (final rejected in [const MotionFrameResult.ambiguous(0.2),
      const MotionFrameResult.noMotion(0.01)]) {
      final detector = LiveSpeedDetector();
      _sample(detector, 0.20, 0);
      _sample(detector, 0.40, 50);
      final update = _frameResult(detector, rejected, 60);
      expect(update.state, LiveSpeedDetectionState.invalidMotion);
      expect(update.statusMessage, contains(rejected.status == MotionFrameStatus.ambiguous
        ? 'Multiple changed regions' : 'Crossing interrupted'));
      expect(update.measurement, isNull);
      expect(_sample(detector, 0.80, 100).measurement, isNull);
    }
  });

  test('broad ambiguous scene still reports too much motion without a centroid', () {
    final detector = LiveSpeedDetector();
    final update = _frameResult(detector, const MotionFrameResult.ambiguous(0.8), 20);
    expect(update.state, LiveSpeedDetectionState.tooMuchMotion);
    expect(update.measurement, isNull);
    expect(update.speedKph, isNull);
  });

  test('invalid frame and discontinuity have distinct rejection guidance', () {
    final detector = LiveSpeedDetector();
    final invalid = _frameResult(detector, const MotionFrameResult.invalidFrame(), 0);
    final discontinuous = _frameResult(detector, const MotionFrameResult.discontinuous(), 20);
    expect(invalid.statusMessage, contains('invalid or unsupported'));
    expect(discontinuous.statusMessage, contains('changed'));
    expect(invalid.measurement, isNull);
    expect(discontinuous.measurement, isNull);
  });

  test('typed frame result preserves original preview timing source', () {
    final detector = LiveSpeedDetector();
    LiveSpeedDetectionUpdate? update;
    for (final (x, ms) in [(0.20, 0), (0.43, 50), (0.66, 100), (0.89, 150)]) {
      update = _frameResult(detector, MotionFrameResult.detected(
        MotionSample(x: x, leftX: x, rightX: x, coverage: 0.02)), ms);
    }
    expect(update!.measurement!.timingSource, FrameTimestampSource.previewArrival);
    expect(update.speedKph, closeTo(144, 0.001));
  });

  test('irregular completed crossing remains consistent with full interior gaps', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    _sample(detector, 0.40, 20);
    _sample(detector, 0.60, 100);
    final result = _sample(detector, 0.80, 130);
    final measurement = result.measurement!;
    expect(measurement.isStructurallyValid, isTrue);
    expect(measurement.maximumObservationGap, const Duration(milliseconds: 80));
    expect(measurement.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 80)));
  });

  test('rejects duplicate timestamps and excessive frame gaps', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    expect(_sample(detector, 0.4, 0).state,
        LiveSpeedDetectionState.invalidMotion);
    _sample(detector, 0.20, 100);
    expect(_sample(detector, 0.40, 300).state,
        LiveSpeedDetectionState.invalidMotion);
  });

  test('rejects a distance change mid-measurement', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    _sample(detector, 0.40, 50);
    expect(_sample(detector, 0.60, 100, distance: 5).state,
        LiveSpeedDetectionState.invalidDistance);
  });

  test('rejects broad movement and non-finite distance', () {
    final detector = LiveSpeedDetector();
    expect(_sample(detector, 0.20, 0, distance: double.nan).state,
        LiveSpeedDetectionState.invalidDistance);
    expect(_sample(detector, 0.20, 50, coverage: 0.9).state,
        LiveSpeedDetectionState.tooMuchMotion);
  });

  test('rejects direction reversal during a crossing', () {
    final detector = LiveSpeedDetector();
    _sample(detector, 0.20, 0);
    _sample(detector, 0.40, 50);
    expect(_sample(detector, 0.35, 100).state,
        LiveSpeedDetectionState.invalidMotion);
  });
}

void _expectCrossingEvidence(LiveGuideMeasurement evidence) {
  expect(evidence.distanceMetres, 4);
  expect(evidence.direction, LiveSpeedDirection.leftToRight);
  expect(evidence.timingSource, FrameTimestampSource.previewArrival);
  expect(evidence.observationCount, 4);
  expect(evidence.entryBracket, const Duration(milliseconds: 30));
  expect(evidence.exitBracket, const Duration(milliseconds: 40));
  expect(evidence.maximumObservationGap, const Duration(milliseconds: 50));
  expect(evidence.peakCoverage, 0.05);
}

LiveSpeedDetectionUpdate _sample(
  LiveSpeedDetector detector, double x, int milliseconds, {
  double distance = 4, double coverage = 0.02,
  FrameTimestampSource source = FrameTimestampSource.previewArrival,
}) => detector.observeMotion(
  normalizedX: x,
  coverage: coverage,
  timestamp: Duration(milliseconds: milliseconds),
  distanceMetres: distance,
  timingSource: source,
);

LiveSpeedDetectionUpdate _frameResult(
  LiveSpeedDetector detector, MotionFrameResult result, int milliseconds,
) => detector.observeFrame(
  result: result,
  timing: FrameTiming(index: milliseconds, timestamp: Duration(milliseconds: milliseconds),
    source: FrameTimestampSource.previewArrival),
  distanceMetres: 4,
);
