import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/services/live_speed_detector.dart';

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

LiveSpeedDetectionUpdate _sample(
  LiveSpeedDetector detector, double x, int milliseconds, {
  double distance = 4, double coverage = 0.02,
}) => detector.observeMotion(
  normalizedX: x,
  coverage: coverage,
  timestamp: Duration(milliseconds: milliseconds),
  distanceMetres: distance,
);
