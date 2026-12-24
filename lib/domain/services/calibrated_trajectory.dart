import 'dart:ui';

import '../../core/errors/analysis_error.dart';
import '../../core/math/calibration_math.dart';
import '../../core/math/statistics.dart';
import '../entities/linear_calibration.dart';
import '../entities/timed_image_point.dart';

class CalibratedTrajectoryFit {
  const CalibratedTrajectoryFit(this.signedMetresPerSecond, this.residualMetres);

  final double signedMetresPerSecond;
  final double residualMetres;
}

/// Shared side-on projection/regression math. The caller must establish source
/// geometry, time provenance, object identity, camera stability and eligibility.
/// This contract does not infer tracker confidence or approve a speed result.
class CalibratedTrajectory {
  CalibratedTrajectory._(this.seconds, this.metres, this.sidewaysResidualMetres);

  final List<double> seconds;
  final List<double> metres;
  final double sidewaysResidualMetres;

  double get displacementMetres => (metres.last - metres.first).abs();

  factory CalibratedTrajectory.fromPoints(
    List<TimedImagePoint> points, LinearCalibration calibration,
  ) {
    _validate(points, calibration);
    final seconds = _seconds(points);
    final metres = _metres(points, calibration);
    final sideways = _sidewaysResidual(points, calibration);
    if (!sideways.isFinite || metres.any((value) => !value.isFinite)) {
      throw const InvalidCalibration();
    }
    return CalibratedTrajectory._(
      List.unmodifiable(seconds), List.unmodifiable(metres), sideways,
    );
  }

  static void _validate(List<TimedImagePoint> points, LinearCalibration calibration) {
    if (!CalibrationMath.isValidLinear(calibration)) throw const InvalidCalibration();
    if (points.length < 2) throw const InsufficientObservations();
    Duration? previous;
    for (final point in points) {
      if (!point.imagePoint.isFinite) throw const InvalidCalibration();
      if (point.timestamp.isNegative || (previous != null && point.timestamp <= previous)) {
        throw const InvalidTimestamps();
      }
      previous = point.timestamp;
    }
  }

  static List<double> _seconds(List<TimedImagePoint> points) =>
      points.map((point) => CalibrationMath.secondsBetween(
        points.first.timestamp, point.timestamp,
      )).toList();

  static List<double> _metres(
    List<TimedImagePoint> points, LinearCalibration calibration,
  ) {
    final origin = CalibrationMath.projectPixels(points.first.imagePoint, calibration);
    return points.map((point) => CalibrationMath.pixelsToMetres(
      CalibrationMath.projectPixels(point.imagePoint, calibration) - origin,
      calibration,
    )).toList();
  }

  static double _sidewaysResidual(
    List<TimedImagePoint> points, LinearCalibration calibration,
  ) {
    final normal = Offset(-calibration.directionY, calibration.directionX);
    final origin = points.first.imagePoint;
    final offsets = points.map((point) {
      final relative = point.imagePoint - origin;
      return (relative.dx * normal.dx + relative.dy * normal.dy).abs();
    }).toList();
    return CalibrationMath.pixelsToMetres(Statistics.median(offsets), calibration);
  }

  CalibratedTrajectoryFit fit(List<int> indices) {
    _validateIndices(indices);
    final x = indices.map((i) => seconds[i]).toList();
    final y = indices.map((i) => metres[i]).toList();
    final slope = Statistics.linearRegressionSlope(x: x, y: y);
    final residual = Statistics.residualRootMeanSquare(x: x, y: y, slope: slope);
    if (!slope.isFinite || !residual.isFinite) throw const InvalidCalibration();
    return CalibratedTrajectoryFit(slope, residual);
  }

  void _validateIndices(List<int> indices) {
    if (indices.length < 2) throw const InsufficientObservations();
    var previous = -1;
    for (final index in indices) {
      if (index <= previous || index >= seconds.length) {
        throw ArgumentError('Invalid trajectory fit indices.');
      }
      previous = index;
    }
  }

  /// Retains the legacy adjacent-velocity MAD policy, including the zero-MAD
  /// fallback. This is not validated outlier rejection or identity tracking.
  List<int> filteredIndices() {
    if (seconds.length < 6) return _allIndices();
    final velocities = _velocities();
    final median = Statistics.median(velocities);
    final mad = Statistics.medianAbsoluteDeviation(velocities);
    if (mad == 0) return _allIndices();
    final accepted = <int>{0};
    for (var i = 0; i < velocities.length; i++) {
      if ((velocities[i] - median).abs() <= mad * 4.5) {
        accepted.add(i);
        accepted.add(i + 1);
      }
    }
    return accepted.toList()..sort();
  }

  List<double> _velocities() => List.generate(seconds.length - 1, (i) {
    final dt = seconds[i + 1] - seconds[i];
    final velocity = (metres[i + 1] - metres[i]) / dt;
    if (!velocity.isFinite) throw const InvalidCalibration();
    return velocity;
  }, growable: false);

  List<int> _allIndices() => List.generate(seconds.length, (i) => i);
}
