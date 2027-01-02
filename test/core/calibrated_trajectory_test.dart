import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/errors/analysis_error.dart';
import 'package:pacelens/domain/entities/linear_calibration.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/timed_image_point.dart';
import 'package:pacelens/domain/services/calibrated_trajectory.dart';
import 'package:pacelens/domain/services/preview_retained_shape.dart';

import '../fixtures/preview_fixture.dart';

LinearCalibration _calibration() => LinearCalibration.fromPoints(
  pointA: const Offset(20, 20),
  pointB: const Offset(100, 20),
  knownDistanceMetres: 8,
);

class _Point implements TimedImagePoint {
  _Point(int micros, double x, [double y = 20])
    : timestamp = Duration(microseconds: micros), imagePoint = Offset(x, y);

  @override
  final Duration timestamp;
  @override
  final Offset imagePoint;
}

class _NativePoint extends _Point implements NativeTimedImagePoint {
  _NativePoint(super.micros, super.x, this.nativeTime);

  @override
  final NativePresentationTime? nativeTime;
}

ManualPreviewPoint _manual(int time, double x, {List<int>? nativeTime}) => ManualPreviewPoint.create(
  metadata: previewMetadata(),
  frame: previewFixture(actualTimestampUs: time, nativeTime: nativeTime),
  imagePoint: Offset(x, 20),
  status: PreviewPointStatus.accepted,
);

void main() {
  test('math accepts manual coordinates and actual-time fixture values without tracker score or index', () {
    final points = [_manual(0, 20), _manual(10000, 30), _manual(30000, 50)];
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    final fit = trajectory.fit(trajectory.filteredIndices());
    expect(trajectory.seconds, [0, 0.01, 0.03]);
    expect(trajectory.displacementMetres, closeTo(3, 1e-9));
    expect(fit.signedMetresPerSecond, closeTo(100, 1e-9));
    expect(fit.residualMetres, closeTo(0, 1e-9));
  });

  test('native trajectory uses rational deltas instead of rounded navigation keys', () {
    final points = [
      _manual(33333, 20, nativeTime: [1, 30]),
      _manual(66667, 30, nativeTime: [4, 60]),
      _manual(100000, 40, nativeTime: [3, 30]),
    ];
    final trajectory = CalibratedTrajectory.fromNativePoints(points, _calibration());
    expect(trajectory.seconds[1], closeTo(1 / 30, 1e-15));
    expect(trajectory.seconds[2], closeTo(2 / 30, 1e-15));
    expect(trajectory.fit([0, 1, 2]).signedMetresPerSecond, closeTo(30, 1e-10));
    expect(trajectory.fit([0, 1, 2]).residualMetres, closeTo(0, 1e-10));
    final rounded = CalibratedTrajectory.fromPoints(points, _calibration());
    expect(rounded.seconds[1], 0.033334);
  });

  test('strict native trajectory refuses missing or contradictory time evidence', () {
    final first = _manual(33333, 20, nativeTime: [1, 30]);
    final wrong = NativePresentationTime.parse([2, 30], const Duration(microseconds: 66667));
    for (final point in <NativeTimedImagePoint>[
      _manual(66667, 30), _NativePoint(70000, 30, wrong),
    ]) {
      expect(() => CalibratedTrajectory.fromNativePoints(
        [first, point], _calibration(),
      ), throwsA(isA<InvalidTimestamps>()));
    }
  });

  test('strict native trajectory refuses duplicate and reversed navigation keys', () {
    final first = _manual(33333, 20, nativeTime: [1, 30]);
    for (final point in [
      _manual(33333, 30, nativeTime: [33333, 1000000]),
      _manual(0, 30, nativeTime: [0, 1]),
    ]) {
      expect(() => CalibratedTrajectory.fromNativePoints(
        [first, point], _calibration(),
      ), throwsA(isA<InvalidTimestamps>()));
    }
  });

  test('shared trajectory refuses inconsistent endpoint direction', () {
    final c = _calibration();
    final calibration = LinearCalibration(
      pointA: c.pointA, pointB: c.pointB, knownDistanceMetres: c.knownDistanceMetres,
      metresPerPixel: c.metresPerPixel, directionX: -c.directionX,
      directionY: -c.directionY, confidence: c.confidence,
    );
    final points = [_Point(0, 20), _Point(10000, 30)];
    expect(() => CalibratedTrajectory.fromPoints(points, calibration),
      throwsA(isA<InvalidCalibration>()));
  });

  test('reverse motion preserves signed slope and perpendicular residual', () {
    final points = [_Point(0, 100, 20), _Point(10000, 90, 21), _Point(30000, 70, 23)];
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    final fit = trajectory.fit([0, 1, 2]);
    expect(fit.signedMetresPerSecond, closeTo(-100, 1e-9));
    expect(fit.residualMetres, closeTo(0, 1e-9));
    expect(trajectory.sidewaysResidualMetres, closeTo(0.1, 1e-9));
  });

  test('signed perpendicular coordinates are immutable, with legacy absolute residual', () {
    final points = [_Point(0, 30, 20), _Point(10000, 40, 19), _Point(30000, 50, 23)];
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    expect(trajectory.perpendicularMetres, [0, closeTo(-0.1, 1e-12), closeTo(0.3, 1e-12)]);
    expect(trajectory.sidewaysResidualMetres, closeTo(0.1, 1e-12));
    expect(() => trajectory.perpendicularMetres.clear(), throwsUnsupportedError);
    expect(PreviewRetainedShape.inspect(trajectory, [1]), isNull);
    expect(PreviewRetainedShape.inspect(trajectory, []), isNull);
  });

  test('duplicate, negative or reversed times are rejected', () {
    for (final points in [
      [_Point(0, 20), _Point(0, 30)],
      [_Point(-1, 20), _Point(0, 30)],
      [_Point(1000, 20), _Point(0, 30)],
    ]) {
      expect(() => CalibratedTrajectory.fromPoints(points, _calibration()), throwsA(isA<InvalidTimestamps>()));
    }
  });

  test('rejects nonfinite geometry and invalid regression indices', () {
    expect(() => CalibratedTrajectory.fromPoints(
      [_Point(0, 20), _Point(1000, double.nan)], _calibration(),
    ), throwsA(isA<InvalidCalibration>()));
    final trajectory = CalibratedTrajectory.fromPoints([_Point(0, 20), _Point(1000, 30)], _calibration());
    for (final indices in [[0, 0], [1, 0], [-1, 0], [0, 2]]) {
      expect(() => trajectory.fit(indices), throwsArgumentError);
    }
    expect(() => trajectory.seconds.clear(), throwsUnsupportedError);
  });

  test('robust fit rejects an isolated position error among noisy points', () {
    final points = [
      _Point(0, 20), _Point(10000, 30), _Point(20000, 41),
      _Point(30000, 100), _Point(40000, 60), _Point(50000, 70),
      _Point(60000, 81),
    ];
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    expect(trajectory.filteredIndices(), [0, 1, 2, 4, 5, 6]);
  });

  test('rejects isolated endpoint and interior errors even with zero MAD', () {
    for (var corrupt = 0; corrupt < 7; corrupt++) {
      final points = List.generate(7, (i) => _Point(
        i * 10000, 20.0 + i * 10 + (i == corrupt ? 80 : 0),
      ));
      final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
      final indices = trajectory.filteredIndices();
      expect(indices, List.generate(7, (i) => i)..remove(corrupt));
      expect(trajectory.fit(indices).signedMetresPerSecond, closeTo(100, 1e-9));
    }
  });

  test('explicit projected residual floor preserves decimated-grid jitter', () {
    final points = List.generate(7, (i) => _Point(
      i * 10000, 20.0 + i * 10 + (i == 3 ? 3 : 0),
    ));
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    expect(trajectory.filteredIndices(), [0, 1, 2, 4, 5, 6]);
    expect(trajectory.filteredIndices(minimumResidualMetres: 0.4), List.generate(7, (i) => i));
    for (final floor in [0.0, -1.0, double.nan, double.infinity]) {
      expect(() => trajectory.filteredIndices(minimumResidualMetres: floor), throwsA(isA<InvalidCalibration>()));
    }
  });

  test('preserves irregularly timed reverse motion with subpixel jitter', () {
    final times = [0, 8000, 19000, 27000, 44000, 59000, 72000];
    final points = List.generate(times.length, (i) => _Point(
      times[i], 100 - times[i] / 1000 + (i.isEven ? 0.4 : -0.4),
    ));
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    expect(trajectory.filteredIndices(), List.generate(times.length, (i) => i));
    expect(trajectory.fit(trajectory.filteredIndices()).signedMetresPerSecond,
      closeTo(-100, 2));
  });
  test('rejects rounded elapsed values that collapse at double precision', () {
    const late = 18014398509481984;
    final points = [_Point(0, 20), _Point(late, 30), _Point(late + 1, 40)];
    expect(() => CalibratedTrajectory.fromPoints(points, _calibration()),
      throwsA(isA<InvalidTimestamps>()));
  });

  test('nonfinite regression slope reports typed calibration failure', () {
    final calibration = LinearCalibration.fromPoints(
      pointA: const Offset(0, 0), pointB: const Offset(1, 0),
      knownDistanceMetres: 1e308,
    );
    final trajectory = CalibratedTrajectory.fromPoints(
      [_Point(0, 0), _Point(1, 1)], calibration,
    );
    expect(() => trajectory.fit([0, 1]), throwsA(isA<InvalidCalibration>()));
  });
}
