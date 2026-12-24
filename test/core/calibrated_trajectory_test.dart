import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/errors/analysis_error.dart';
import 'package:pacelens/domain/entities/linear_calibration.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/timed_image_point.dart';
import 'package:pacelens/domain/services/calibrated_trajectory.dart';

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

ManualPreviewPoint _manual(int time, double x) => ManualPreviewPoint.create(
  metadata: previewMetadata(),
  frame: previewFixture(actualTimestampUs: time),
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

  test('reverse motion preserves signed slope and perpendicular residual', () {
    final points = [_Point(0, 100, 20), _Point(10000, 90, 21), _Point(30000, 70, 23)];
    final trajectory = CalibratedTrajectory.fromPoints(points, _calibration());
    final fit = trajectory.fit([0, 1, 2]);
    expect(fit.signedMetresPerSecond, closeTo(-100, 1e-9));
    expect(fit.residualMetres, closeTo(0, 1e-9));
    expect(trajectory.sidewaysResidualMetres, closeTo(0.1, 1e-9));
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
}
