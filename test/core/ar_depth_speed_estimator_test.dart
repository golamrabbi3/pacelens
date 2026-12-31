import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/ar_depth_motion_sample.dart';
import 'package:pacelens/domain/services/ar_depth_speed_estimator.dart';

ArDepthMotionSample _sample(int micros, double x, {
  double confidence = 0.9, String trackingState = 'normal',
}) => ArDepthMotionSample(
  timestamp: Duration(microseconds: micros), xMetres: x,
  yMetres: 0, zMetres: 0, confidence: confidence,
  trackingState: trackingState,
);

void main() {
  group('ArDepthMotionSample', () {
    test('parses normal samples and measures 3D distance', () {
      final sample = ArDepthMotionSample.fromMap({
        'timestampUs': 500000,
        'xMetres': 0.0,
        'yMetres': 0.0,
        'zMetres': 0.0,
        'confidence': 0.9,
        'trackingState': 'normal',
      });
      final next = ArDepthMotionSample.fromMap({
        'timestampUs': 1000000,
        'xMetres': 3.0,
        'yMetres': 4.0,
        'zMetres': 0.0,
        'confidence': 0.8,
        'trackingState': 'normal',
      });

      expect(sample.timestamp, const Duration(milliseconds: 500));
      expect(sample.distanceTo(next), 5);
    });

    test('rejects missing depth values', () {
      expect(
        () => ArDepthMotionSample.fromMap({
          'timestampUs': 1,
          'xMetres': 0.0,
          'confidence': 0.9,
        }),
        throwsFormatException,
      );
    });
  });

  group('ArDepthSpeedEstimator', () {
    test('calculates mph from consecutive world positions', () {
      final estimator = ArDepthSpeedEstimator();

      var update = estimator.observe(
        const ArDepthMotionSample(
          timestamp: Duration.zero,
          xMetres: 0,
          yMetres: 0,
          zMetres: 0,
          confidence: 0.9,
          trackingState: 'normal',
        ),
      );
      expect(update.state, ArDepthSpeedState.waitingForMotion);

      update = estimator.observe(
        const ArDepthMotionSample(
          timestamp: Duration(seconds: 1),
          xMetres: 10,
          yMetres: 0,
          zMetres: 0,
          confidence: 0.8,
          trackingState: 'normal',
        ),
      );

      expect(update.state, ArDepthSpeedState.tracking);
      expect(update.speedKph, closeTo(36, 0.001));
      expect(update.speedMph, closeTo(22.369, 0.001));
    });

    test('reports low confidence and invalid timestamps', () {
      final estimator = ArDepthSpeedEstimator();

      var update = estimator.observe(
        const ArDepthMotionSample(
          timestamp: Duration.zero,
          xMetres: 0,
          yMetres: 0,
          zMetres: 0,
          confidence: 0.1,
          trackingState: 'limited',
        ),
      );
      expect(update.state, ArDepthSpeedState.lowConfidence);

      update = estimator.observe(
        const ArDepthMotionSample(
          timestamp: Duration.zero,
          xMetres: 1,
          yMetres: 0,
          zMetres: 0,
          confidence: 0.9,
          trackingState: 'normal',
        ),
      );
      expect(update.state, ArDepthSpeedState.waitingForMotion);
      expect(estimator.observe(_sample(0, 2)).state,
          ArDepthSpeedState.invalidTimestamp);
      expect(estimator.observe(_sample(1, 2)).state,
          ArDepthSpeedState.waitingForMotion);
    });
    test('rejects unreliable samples without bridging the gap', () {
      for (final bad in [
        _sample(1000, 10, confidence: 0.1),
        _sample(1000, 10, confidence: 1.1),
        _sample(1000, double.nan),
        _sample(1000, 10, trackingState: 'limited'),
      ]) {
        final estimator = ArDepthSpeedEstimator()..observe(_sample(0, 0));
        expect(estimator.observe(bad).speedKph, isNull);
        expect(estimator.observe(_sample(2000, 20)).speedKph, isNull);
        expect(estimator.observe(_sample(3000, 21)).speedKph, closeTo(3600, 1e-8));
      }
    });

    test('overflowing position difference clears the baseline', () {
      final estimator = ArDepthSpeedEstimator()..observe(_sample(0, -1e308));
      expect(estimator.observe(_sample(1000, 1e308)).speedKph, isNull);
      expect(estimator.observe(_sample(2000, 1)).speedKph, isNull);
    });

    test('pair confidence cannot exceed the weaker endpoint', () {
      final estimator = ArDepthSpeedEstimator()
        ..observe(_sample(0, 0, confidence: 0.5));
      expect(estimator.observe(_sample(1000, 1)).confidence, 0.5);
    });

    test('wire rejects fractional timestamps and out-of-range confidence', () {
      final valid = <Object?, Object?>{
        'timestampUs': 1000, 'xMetres': 0, 'yMetres': 0,
        'zMetres': 0, 'confidence': 0.9, 'trackingState': 'normal',
      };
      for (final bad in [
        {...valid, 'timestampUs': 1000.5},
        {...valid, 'timestampUs': double.infinity},
        {...valid, 'confidence': -0.1},
        {...valid, 'confidence': 1.1},
      ]) {
        expect(() => ArDepthMotionSample.fromMap(bad), throwsFormatException);
      }
    });
  });
}
