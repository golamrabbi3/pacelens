import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/errors/analysis_error.dart';
import 'package:pacelens/domain/entities/ball_observation.dart';
import 'package:pacelens/domain/entities/linear_calibration.dart';
import 'package:pacelens/domain/entities/speed_analysis_result.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/speed_estimator.dart';
import 'package:pacelens/domain/services/synthetic_analysis_service.dart';

List<BallObservation> _atTimes(SyntheticAnalysisFixture fixture, List<int> times) =>
    List.generate(times.length, (i) => fixture.observations[i].copyWith(
      timestamp: Duration(microseconds: times[i]),
      imagePoint: Offset(160 + times[i] * 0.0015, 360),
    ));

SpeedAnalysisResult _estimate(SyntheticAnalysisFixture fixture, List<BallObservation> points) =>
    const SpeedEstimator().estimate(
      calibration: fixture.calibration, observations: points,
      metadata: fixture.metadata, cameraMotionScore: 0,
    );

void main() {
  const estimator = SpeedEstimator();

  test(
    'estimates constant-speed synthetic trajectories at 20, 30, and 40 m/s',
    () {
      for (final speed in [20.0, 30.0, 40.0]) {
        final fixture = const SyntheticAnalysisService().generate(
          metresPerSecond: speed,
          includeOutlier: false,
          includeDroppedFrame: false,
          noisePixels: 0,
        );

        final result = estimator.estimate(
          calibration: fixture.calibration,
          observations: fixture.observations,
          metadata: fixture.metadata,
          cameraMotionScore: 0,
        );

        expect(result.confidence, isNot(AnalysisConfidence.failed));
        expect(result.releaseSpeedKph, closeTo(speed * 3.6, 1.0));
        expect(result.releaseSpeedMph, closeTo(speed * 2.236936, 1.0));
      }
    },
  );

  test('handles dropped frames and noisy observations with an outlier', () {
    final fixture = const SyntheticAnalysisService().generate();

    final result = estimator.estimate(
      calibration: fixture.calibration,
      observations: fixture.observations,
      metadata: fixture.metadata,
      cameraMotionScore: 0.05,
    );

    expect(result.confidence, isNot(AnalysisConfidence.failed));
    expect(result.releaseSpeedKph, closeTo(108, 8));
    expect(result.rejectedObservations, greaterThanOrEqualTo(1));
  });

  test('contradictory stored scale cannot produce a synthetic speed result', () {
    final fixture = const SyntheticAnalysisService().generate();
    final c = fixture.calibration;
    final calibration = LinearCalibration(
      pointA: c.pointA, pointB: c.pointB, knownDistanceMetres: c.knownDistanceMetres,
      metresPerPixel: c.metresPerPixel * 2, directionX: c.directionX,
      directionY: c.directionY, confidence: c.confidence,
    );
    final result = estimator.estimate(calibration: calibration,
      observations: fixture.observations, metadata: fixture.metadata, cameraMotionScore: 0);
    expect(result.hasSpeed, isFalse);
    expect(result.warnings.single.message, 'Calibration is invalid.');
  });

  test('synthetic duration contains every generated presentation timestamp', () {
    final fixture = const SyntheticAnalysisService().generate(
      frameCount: 18, fps: 120, includeDroppedFrame: false,
    );
    expect(fixture.metadata.duration, const Duration(milliseconds: 150));
    expect(fixture.observations.last.timestamp, lessThan(fixture.metadata.duration));
  });

  test('rejects negative or out-of-duration observations before filtering', () {
    final fixture = const SyntheticAnalysisService().generate();
    for (final timestamp in [
      const Duration(microseconds: -1), fixture.metadata.duration,
      fixture.metadata.duration + const Duration(microseconds: 1),
    ]) {
      final points = [...fixture.observations];
      points[0] = points[0].copyWith(timestamp: timestamp, isAccepted: false);
      expect(() => _estimate(fixture, points), throwsA(isA<InvalidTimestamps>()));
    }
  });

  test('retained fit allows the exact shared gap cap but rejects one microsecond over', () {
    final fixture = const SyntheticAnalysisService().generate(frameCount: 30);
    final atCap = _atTimes(fixture, [0, 10000, 20000, 30000, 130000, 140000, 150000, 160000]);
    final beyond = _atTimes(fixture, [0, 10000, 20000, 30000, 130001, 140001, 150001, 160001]);
    expect(_estimate(fixture, atCap).releaseSpeedKph, closeTo(108, 1e-8));
    final failed = _estimate(fixture, beyond);
    expect(failed.hasSpeed, isFalse);
    expect(failed.warnings.single.message, 'The retained trajectory has an excessive timing gap.');
  });

  test('gap created by excluded interpolated points withholds both fits', () {
    final fixture = const SyntheticAnalysisService().generate(
      frameCount: 30, includeOutlier: false, includeDroppedFrame: false,
    );
    final points = fixture.observations.map((point) => point.frameIndex >= 6 &&
        point.frameIndex <= 18 ? point.copyWith(source: ObservationSource.interpolated) : point).toList();
    final failed = _estimate(fixture, points);
    expect(failed.hasSpeed, isFalse);
    expect(failed.averageSpeedKph, isNull);
    expect(failed.rejectedObservations, 13);
  });

  test('outlier rejection cannot bridge an excessive retained gap', () {
    final fixture = const SyntheticAnalysisService().generate(frameCount: 30);
    final points = _atTimes(fixture, [0, 10000, 20000, 80000, 140000, 150000, 160000, 170000]);
    points[3] = points[3].copyWith(imagePoint: const Offset(900, 360));
    final failed = _estimate(fixture, points);
    expect(failed.hasSpeed, isFalse);
    expect(failed.rejectedObservations, 1);
    expect(failed.warnings.single.message, 'The retained trajectory has an excessive timing gap.');
  });

  test('fails on duplicated timestamps', () {
    final fixture = const SyntheticAnalysisService().generate(
      includeOutlier: false,
    );
    final duplicated = [...fixture.observations];
    duplicated[2] = duplicated[2].copyWith(timestamp: duplicated[1].timestamp);

    expect(
      () => estimator.estimate(
        calibration: fixture.calibration,
        observations: duplicated,
        metadata: fixture.metadata,
        cameraMotionScore: 0,
      ),
      throwsA(anything),
    );
  });

  test('fails when there are too few real observations', () {
    final fixture = const SyntheticAnalysisService().generate();
    final result = estimator.estimate(
      calibration: fixture.calibration,
      observations: fixture.observations.take(3).toList(),
      metadata: fixture.metadata,
      cameraMotionScore: 0,
    );

    expect(result.confidence, AnalysisConfidence.failed);
    expect(
      result.warnings.single.message,
      'The ball was tracked for too few frames.',
    );
  });

  test('degrades confidence below 120 fps', () {
    final fixture = const SyntheticAnalysisService().generate(
      fps: 60,
      includeOutlier: false,
    );
    final result = estimator.estimate(
      calibration: fixture.calibration,
      observations: fixture.observations,
      metadata: VideoMetadata(
        uri: fixture.metadata.uri,
        width: fixture.metadata.width,
        height: fixture.metadata.height,
        nominalFps: 60,
        duration: fixture.metadata.duration,
        hasStableTimestamps: true,
        isLikelyReencoded: false,
      ),
      cameraMotionScore: 0,
    );

    expect(
      result.confidence.index,
      greaterThanOrEqualTo(AnalysisConfidence.medium.index),
    );
    expect(
      result.warnings.map((warning) => warning.message),
      contains('120 FPS or higher is recommended.'),
    );
  });

  test('excludes interpolated points from critical estimate', () {
    final fixture = const SyntheticAnalysisService().generate(
      includeOutlier: false,
    );
    final interpolated = fixture.observations.map((observation) {
      if (observation.frameIndex == 5 || observation.frameIndex == 6) {
        return observation.copyWith(source: ObservationSource.interpolated);
      }
      return observation;
    }).toList();

    final result = estimator.estimate(
      calibration: fixture.calibration,
      observations: interpolated,
      metadata: fixture.metadata,
      cameraMotionScore: 0,
    );

    expect(result.confidence, isNot(AnalysisConfidence.failed));
    expect(result.observationsUsed, lessThan(fixture.observations.length));
  });

  test('supports reversed movement by reporting positive speed', () {
    final calibration = LinearCalibration.fromPoints(
      pointA: const Offset(100, 100),
      pointB: const Offset(500, 100),
      knownDistanceMetres: 8,
      frameSize: const Size(640, 360),
    );
    final observations = List.generate(10, (index) {
      return BallObservation(
        frameIndex: index,
        timestamp: Duration(microseconds: (index / 120 * 1000000).round()),
        imagePoint: Offset(450 - index * 12.5, 100),
        confidence: 0.9,
        source: ObservationSource.manual,
        isAccepted: true,
      );
    });
    final result = estimator.estimate(
      calibration: calibration,
      observations: observations,
      metadata: VideoMetadata(
        uri: Uri.parse('synthetic://reverse'),
        width: 640,
        height: 360,
        nominalFps: 120,
        duration: const Duration(milliseconds: 100),
        hasStableTimestamps: true,
        isLikelyReencoded: false,
      ),
      cameraMotionScore: 0,
    );

    expect(result.releaseSpeedKph, greaterThan(0));
    expect(result.maximumLikelySpeedKph! - result.releaseSpeedKph!,
        closeTo(2, 0.1));
  });
  test('excludes uncertain and out-of-frame points', () {
    final fixture = const SyntheticAnalysisService().generate(
      includeOutlier: false, includeDroppedFrame: false,
    );
    final observations = [...fixture.observations];
    observations[3] = observations[3].copyWith(isUncertain: true);
    observations[5] = observations[5].copyWith(imagePoint: const Offset(-1, 0));
    final result = estimator.estimate(
      calibration: fixture.calibration, observations: observations,
      metadata: fixture.metadata, cameraMotionScore: 0,
    );
    expect(result.hasSpeed, isTrue);
    expect(result.rejectedObservations, greaterThanOrEqualTo(2));
  });

  test('rejects non-finite camera movement', () {
    final fixture = const SyntheticAnalysisService().generate();
    final result = estimator.estimate(
      calibration: fixture.calibration, observations: fixture.observations,
      metadata: fixture.metadata, cameraMotionScore: double.nan,
    );
    expect(result.hasSpeed, isFalse);
  });

  test('invalid one-point configuration cannot produce a fit', () {
    final fixture = const SyntheticAnalysisService().generate();
    final result = const SpeedEstimator(
      config: SpeedEstimatorConfig(minimumRealObservations: 1),
    ).estimate(
      calibration: fixture.calibration,
      observations: fixture.observations.take(1).toList(),
      metadata: fixture.metadata,
      cameraMotionScore: 0,
    );
    expect(result.hasSpeed, isFalse);
  });

  test('rejects a high-confidence first-point error before choosing release window', () {
    final fixture = const SyntheticAnalysisService().generate(
      includeOutlier: false, includeDroppedFrame: false, noisePixels: 0,
    );
    final observations = [...fixture.observations];
    observations[0] = observations[0].copyWith(imagePoint: const Offset(900, 360));
    final result = estimator.estimate(
      calibration: fixture.calibration, observations: observations,
      metadata: fixture.metadata, cameraMotionScore: 0,
    );
    expect(result.releaseSpeedKph, closeTo(108, 0.1));
    expect(result.rejectedObservations, 1);
  });

  test('fails when retained observations do not span minimum measurement time', () {
    final fixture = const SyntheticAnalysisService().generate(
      includeOutlier: false, includeDroppedFrame: false, noisePixels: 0,
    );
    final times = [0, 40000, 45000, 50000, 55000, 60000];
    final observations = List.generate(times.length, (i) {
      return fixture.observations[i].copyWith(
        timestamp: Duration(microseconds: times[i]),
        imagePoint: Offset(i == 0 ? 900.0 : 160 + times[i] * 0.0015, 360),
      );
    });
    final result = estimator.estimate(
      calibration: fixture.calibration, observations: observations,
      metadata: fixture.metadata, cameraMotionScore: 0,
    );
    expect(result.hasSpeed, isFalse);
    expect(result.rejectedObservations, 1);
  });
  test('rejects nonnormalized observation confidence before fitting', () {
    final fixture = const SyntheticAnalysisService().generate(
      includeOutlier: false, includeDroppedFrame: false, noisePixels: 0,
    );
    final points = [...fixture.observations];
    points[5] = points[5].copyWith(confidence: 1.1);
    points[6] = points[6].copyWith(confidence: -0.1);
    final result = _estimate(fixture, points);
    expect(result.hasSpeed, isTrue);
    expect(result.rejectedObservations, 2);
  });

  test('invalid configured thresholds never bypass confidence or motion gates', () {
    final fixture = const SyntheticAnalysisService().generate();
    for (final config in [
      const SpeedEstimatorConfig(minimumConfidence: -0.1),
      const SpeedEstimatorConfig(maximumCameraMotionScore: double.nan),
    ]) {
      final result = SpeedEstimator(config: config).estimate(
        calibration: fixture.calibration, observations: fixture.observations,
        metadata: fixture.metadata, cameraMotionScore: 0.5,
      );
      expect(result.hasSpeed, isFalse);
    }
  });

  test('projection overflow produces a failed result rather than an exception', () {
    final fixture = const SyntheticAnalysisService().generate();
    final calibration = LinearCalibration.fromPoints(
      pointA: const Offset(0, 0), pointB: const Offset(1, 0),
      knownDistanceMetres: 1e308,
    );
    final result = estimator.estimate(
      calibration: calibration, observations: fixture.observations,
      metadata: fixture.metadata, cameraMotionScore: 0,
    );
    expect(result.hasSpeed, isFalse);
    expect(result.releaseSpeedKph, isNull);
  });

  test('finite slope with overflowing unit conversion withholds both rates', () {
    final fixture = const SyntheticAnalysisService().generate(frameCount: 30);
    final result = estimator.estimate(
      calibration: _extremeCalibration(), observations: _extremePoints(fixture),
      metadata: fixture.metadata, cameraMotionScore: 0,
    );
    expect(result.hasSpeed, isFalse);
    expect(result.averageSpeedKph, isNull);
    expect(result.maximumLikelySpeedKph, isNull);
  });
}

LinearCalibration _extremeCalibration() => LinearCalibration.fromPoints(
  pointA: const Offset(160, 360), pointB: const Offset(161, 360),
  knownDistanceMetres: math.pow(2, 1019).toDouble(),
);

List<BallObservation> _extremePoints(SyntheticAnalysisFixture fixture) =>
    List.generate(4, (i) => fixture.observations[i].copyWith(
      timestamp: Duration(microseconds: i * 62500),
      imagePoint: Offset(160.0 + i, 360),
      confidence: 0.9,
    ));
