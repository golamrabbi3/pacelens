import 'dart:math' as math;
import 'dart:ui';

import '../../core/errors/analysis_error.dart';
import '../../core/math/calibration_math.dart';
import '../../core/math/statistics.dart';
import '../entities/linear_calibration.dart';
import '../entities/native_presentation_time.dart';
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
  CalibratedTrajectory._(
    this.seconds, this.metres, this.perpendicularMetres,
    this.sidewaysResidualMetres, this._metresPerPixel,
  );

  final List<double> seconds;
  final List<double> metres;
  /// Signed perpendicular offsets from the first input point.
  final List<double> perpendicularMetres;
  final double sidewaysResidualMetres;
  final double _metresPerPixel;

  double get displacementMetres => (metres.last - metres.first).abs();

  factory CalibratedTrajectory.fromPoints(
    List<TimedImagePoint> points, LinearCalibration calibration,
  ) {
    _validate(points, calibration);
    return _project(points, calibration, _seconds(points));
  }

  /// Strict native presentation-time path. Requires a rational value matching
  /// every rounded navigation key; no fallback to nominal FPS or UI time.
  /// Callers still own geometry, source identity and physical timing gates.
  factory CalibratedTrajectory.fromNativePoints(
    List<NativeTimedImagePoint> points, LinearCalibration calibration,
  ) {
    _validate(points, calibration);
    return _project(points, calibration, _nativeSeconds(points));
  }

  static CalibratedTrajectory _project(
    List<TimedImagePoint> points, LinearCalibration calibration, List<double> seconds,
  ) {
    final metres = _metres(points, calibration);
    final perpendicular = _perpendicularMetres(points, calibration);
    final sideways = Statistics.median(perpendicular.map((value) => value.abs()).toList());
    if (!sideways.isFinite || metres.any((value) => !value.isFinite) ||
        perpendicular.any((value) => !value.isFinite)) {
      throw const InvalidCalibration();
    }
    return CalibratedTrajectory._(
      List.unmodifiable(seconds), List.unmodifiable(metres),
      List.unmodifiable(perpendicular), sideways,
      calibration.metresPerPixel,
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
      _validatedSeconds(points.map((point) => CalibrationMath.secondsBetween(
        points.first.timestamp, point.timestamp,
      )));

  static List<double> _validatedSeconds(Iterable<double> elapsedTimes) {
    final seconds = <double>[];
    for (final elapsed in elapsedTimes) {
      if (!elapsed.isFinite || (seconds.isNotEmpty && elapsed <= seconds.last)) {
        throw const InvalidTimestamps();
      }
      seconds.add(elapsed);
    }
    return seconds;
  }

  static NativePresentationTime _requiredTime(NativeTimedImagePoint point) {
    final time = point.nativeTime;
    if (time == null || !time.matchesRounded(point.timestamp)) {
      throw const InvalidTimestamps();
    }
    return time;
  }

  static List<double> _nativeSeconds(List<NativeTimedImagePoint> points) {
    final origin = _requiredTime(points.first);
    return _validatedSeconds(points.map((point) => _requiredTime(point).secondsSince(origin)));
  }

  static List<double> _metres(
    List<TimedImagePoint> points, LinearCalibration calibration,
  ) {
    final origin = CalibrationMath.projectPixels(points.first.imagePoint, calibration);
    return points.map((point) => CalibrationMath.pixelsToMetres(
      CalibrationMath.projectPixels(point.imagePoint, calibration) - origin,
      calibration,
    )).toList();
  }

  static List<double> _perpendicularMetres(
    List<TimedImagePoint> points, LinearCalibration calibration,
  ) {
    final normal = Offset(-calibration.directionY, calibration.directionX);
    final origin = points.first.imagePoint;
    return points.map((point) {
      final relative = point.imagePoint - origin;
      final projection = relative.dx * normal.dx + relative.dy * normal.dy;
      return CalibrationMath.pixelsToMetres(projection, calibration);
    }).toList();
  }

  CalibratedTrajectoryFit fit(List<int> indices) {
    _validateIndices(indices);
    final x = indices.map((i) => seconds[i]).toList();
    final y = indices.map((i) => metres[i]).toList();
    final slope = Statistics.linearRegressionSlope(x: x, y: y);
    if (!slope.isFinite) throw const InvalidCalibration();
    final residual = Statistics.residualRootMeanSquare(x: x, y: y, slope: slope);
    if (!residual.isFinite) throw const InvalidCalibration();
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

  /// Reject isolated projected-position errors against a robust linear fit.
  /// The two-pixel floor and MAD multiplier are unvalidated heuristics, not
  /// tracking identity checks or a statistical confidence interval.
  List<int> filteredIndices({double? minimumResidualMetres}) {
    final floor = minimumResidualMetres ?? 2 * _metresPerPixel;
    if (!floor.isFinite || floor <= 0) throw const InvalidCalibration();
    if (seconds.length < 6) return _allIndices();
    final slope = _medianPairSlope();
    final offsets = _intercepts(slope);
    final centre = Statistics.median(offsets);
    final mad = Statistics.medianAbsoluteDeviation(offsets);
    final tolerance = math.max(floor, 4.5 * mad);
    if (!tolerance.isFinite) throw const InvalidCalibration();
    return _allIndices().where((i) => (offsets[i] - centre).abs() <= tolerance).toList();
  }

  // Disjoint, long-baseline pairs avoid magnifying adjacent-frame jitter.
  // Linear auxiliary storage; no all-pairs slope matrix.
  double _medianPairSlope() {
    final lag = (seconds.length + 1) ~/ 2;
    final slopes = List.generate(seconds.length - lag, (i) =>
      (metres[i + lag] - metres[i]) / (seconds[i + lag] - seconds[i]),
    );
    if (slopes.any((value) => !value.isFinite)) throw const InvalidCalibration();
    return Statistics.median(slopes);
  }

  List<double> _intercepts(double slope) {
    final offsets = List.generate(seconds.length, (i) => metres[i] - slope * seconds[i]);
    if (offsets.any((value) => !value.isFinite)) throw const InvalidCalibration();
    return offsets;
  }

  List<int> _allIndices() => List.generate(seconds.length, (i) => i);
}
