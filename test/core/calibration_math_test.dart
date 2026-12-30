import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/errors/analysis_error.dart';
import 'package:pacelens/core/math/calibration_math.dart';
import 'package:pacelens/core/math/speed_units.dart';
import 'package:pacelens/domain/entities/linear_calibration.dart';

LinearCalibration _explicit({
  Offset pointB = const Offset(110, 20),
  double scale = 0.05,
  double dx = 1,
  double dy = 0,
  double confidence = 0.8,
}) => LinearCalibration(
  pointA: const Offset(10, 20), pointB: pointB,
  knownDistanceMetres: 5, metresPerPixel: scale,
  directionX: dx, directionY: dy, confidence: confidence,
);

void main() {
  test('validates endpoint-derived scale, direction and finite confidence', () {
    expect(CalibrationMath.isValidLinear(_explicit()), isTrue);
    for (final calibration in [
      _explicit(scale: 0.1), _explicit(dx: -1), _explicit(dx: 0, dy: 1),
      _explicit(pointB: const Offset(10, 20)),
      _explicit(pointB: const Offset(double.infinity, 20)),
      _explicit(confidence: double.nan), _explicit(confidence: 1.1),
    ]) {
      expect(CalibrationMath.isValidLinear(calibration), isFalse);
    }
  });

  test('valid reversed diagonal calibration passes consistency gate', () {
    final calibration = LinearCalibration.fromPoints(
      pointA: const Offset(110, 120), pointB: const Offset(10, 20),
      knownDistanceMetres: 3,
    );
    expect(CalibrationMath.isValidLinear(calibration), isTrue);
    expect(calibration.directionX, isNegative);
    expect(calibration.directionY, isNegative);
  });

  test('creation refuses nonfinite and degenerate frame dimensions', () {
    for (final size in [const Size(double.infinity, 100),
        const Size(200, double.nan), const Size(200, 0)]) {
      expect(() => CalibrationMath.createLinear(
        pointA: const Offset(10, 0), pointB: const Offset(110, 0),
        knownDistanceMetres: 5, frameSize: size,
      ), throwsA(isA<InvalidCalibration>()));
    }
  });

  test('direct endpoint factory rejects underflow and overflow of scale', () {
    for (final (pointB, distance) in [
      (const Offset(100, 0), double.minPositive),
      (const Offset(0.5, 0), double.maxFinite),
    ]) {
      expect(() => LinearCalibration.fromPoints(
        pointA: Offset.zero, pointB: pointB, knownDistanceMetres: distance,
      ), throwsFormatException);
    }
  });

  test('calculates calibration distance and normalized direction', () {
    final calibration = CalibrationMath.createLinear(
      pointA: const Offset(10, 20),
      pointB: const Offset(110, 20),
      knownDistanceMetres: 5,
      frameSize: const Size(200, 100),
    );

    expect(calibration.pixelDistance, 100);
    expect(calibration.metresPerPixel, 0.05);
    expect(calibration.directionX, 1);
    expect(calibration.directionY, 0);
  });

  test(
    'projects point onto calibration line and converts pixels to metres',
    () {
      final calibration = CalibrationMath.createLinear(
        pointA: const Offset(100, 50),
        pointB: const Offset(500, 50),
        knownDistanceMetres: 20,
        frameSize: const Size(640, 360),
      );

      final projected = CalibrationMath.projectPixels(
        const Offset(350, 80),
        calibration,
      );
      expect(projected, 250);
      expect(CalibrationMath.pixelsToMetres(projected, calibration), 12.5);
    },
  );

  test('converts timestamps and speed units', () {
    final seconds = CalibrationMath.secondsBetween(
      const Duration(milliseconds: 100),
      const Duration(milliseconds: 350),
    );

    expect(seconds, 0.25);
    expect(SpeedUnits.metresPerSecondToKph(30), 108);
    expect(SpeedUnits.metresPerSecondToMph(30), closeTo(67.108, 0.001));
  });

  test('rejects invalid calibration', () {
    expect(
      () => CalibrationMath.createLinear(
        pointA: Offset.zero,
        pointB: Offset.zero,
        knownDistanceMetres: 10,
        frameSize: const Size(640, 360),
      ),
      throwsA(isA<InvalidCalibration>()),
    );
  });
}
