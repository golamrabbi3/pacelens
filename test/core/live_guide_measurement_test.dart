import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/math/speed_units.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/live_guide_measurement.dart';

LiveGuideMeasurement _measurement({
  int elapsedUs = 100000,
  int observations = 4,
  int entryUs = 40000,
  int exitUs = 50000,
  int maxGapUs = 60000,
  double distance = 4,
  double? speed,
}) => LiveGuideMeasurement(
  distanceMetres: distance,
  elapsed: Duration(microseconds: elapsedUs),
  speedKph: speed ?? SpeedUnits.distanceOverDurationKph(
    distance, Duration(microseconds: elapsedUs)) ?? 0,
  direction: LiveSpeedDirection.leftToRight,
  timingSource: FrameTimestampSource.previewArrival,
  observationCount: observations,
  maximumObservationGap: Duration(microseconds: maxGapUs),
  entryBracket: Duration(microseconds: entryUs),
  exitBracket: Duration(microseconds: exitUs),
  peakCoverage: 0.02,
);

void main() {
  test('speed must agree with distance and microsecond duration', () {
    expect(_measurement(speed: 144).isStructurallyValid, isTrue);
    expect(_measurement(speed: 145).isStructurallyValid, isFalse);
    expect(_measurement(speed: 144 * (1 + 1e-10)).isStructurallyValid, isTrue);
    expect(_measurement(speed: double.infinity).isStructurallyValid, isFalse);
    expect(_measurement(distance: double.nan, speed: 144).isStructurallyValid, isFalse);
  });

  test('elapsed interval cannot exceed the complete observed brackets and gaps', () {
    expect(_measurement(elapsedUs: 150000).isStructurallyValid, isTrue);
    expect(_measurement(elapsedUs: 150001).isStructurallyValid, isFalse);
    expect(_measurement(elapsedUs: 60000).isStructurallyValid, isTrue);
    expect(_measurement(elapsedUs: 59999).isStructurallyValid, isFalse);
  });

  test('three observations have no interior gap and require correct maximum', () {
    expect(_measurement(observations: 3, elapsedUs: 90000, maxGapUs: 50000)
      .isStructurallyValid, isTrue);
    expect(_measurement(observations: 3, elapsedUs: 90001, maxGapUs: 50000)
      .isStructurallyValid, isFalse);
    expect(_measurement(observations: 3, elapsedUs: 80000)
      .isStructurallyValid, isFalse);
  });

  test('every additional full interior gap contributes at least one microsecond', () {
    expect(_measurement(observations: 5, elapsedUs: 60001).isStructurallyValid, isTrue);
    expect(_measurement(observations: 5, elapsedUs: 60000).isStructurallyValid, isFalse);
    expect(_measurement(observations: 5, elapsedUs: 2, maxGapUs: 50000)
      .isStructurallyValid, isTrue);
    expect(_measurement(observations: 5, elapsedUs: 1, maxGapUs: 50000)
      .isStructurallyValid, isFalse);
  });

  test('large observation counts do not overflow bounds arithmetic', () {
    expect(_measurement(observations: 1000000000000000, elapsedUs: 100000)
      .isStructurallyValid, isFalse);
  });

  test('shared rate refuses invalid or overflowing displacement and elapsed time', () {
    expect(SpeedUnits.distanceOverDurationKph(4, const Duration(milliseconds: 100)),
      closeTo(144, 1e-9));
    expect(SpeedUnits.distanceOverDurationKph(4, Duration.zero), isNull);
    expect(SpeedUnits.distanceOverDurationKph(-1, const Duration(seconds: 1)), isNull);
    expect(SpeedUnits.distanceOverDurationKph(double.maxFinite, const Duration(microseconds: 1)), isNull);
  });
}
