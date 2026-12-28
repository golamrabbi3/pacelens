import 'dart:math' as math;

import '../../core/errors/analysis_error.dart';
import '../entities/native_presentation_time.dart';
import 'preview_grid_sensitivity.dart';
import 'preview_retained_shape.dart';
import 'preview_template_tracker.dart';
import 'preview_trajectory_preparation.dart';
import 'speed_estimator.dart';

enum PreviewQualityIssue {
  tooFewRetained,
  tooShort,
  boundaryRejected,
  longGap,
  insufficientDisplacement,
  directionReversal,
  sidewaysDeviation,
  highFitResidual,
}

/// Mathematical diagnostics of the selected window, not an accuracy or
/// identity confidence score. No release point or speed is inferred.
class PreviewTrajectoryQuality {
  const PreviewTrajectoryQuality._({
    required this.acceptedCount,
    required this.candidateCount,
    required this.excludedTimes,
    required this.retainedSpanSeconds,
    required this.longestGapSeconds,
    required this.projectedSampleStepMetres,
    required this.shape,
    required this.sensitivity,
    required this.issues,
  });

  final int acceptedCount;
  final int candidateCount;
  final List<Duration> excludedTimes;
  int get retainedCount => acceptedCount - excludedTimes.length;
  final double retainedSpanSeconds;
  final double longestGapSeconds;
  final double projectedSampleStepMetres;
  final PreviewRetainedShape? shape;
  final PreviewGridSensitivity sensitivity;
  final List<PreviewQualityIssue> issues;

  // Reuse the existing recorded estimator's minimum count/window policy;
  // the 100 ms gap cap matches the existing bounded tracking assistance.
  static const _minimum = SpeedEstimatorConfig();

  static PreviewTrajectoryQuality inspect(PreparedPreviewTrajectory data) {
    final step = _sampleStep(data);
    final retained = data.trajectory.filteredIndices(minimumResidualMetres: 2 * step);
    final stats = _RetainedStats(data, retained);
    return PreviewTrajectoryQuality._(
      acceptedCount: data.trajectory.seconds.length,
      candidateCount: data.candidateCount,
      excludedTimes: List.unmodifiable(_excludedTimes(data, retained)),
      retainedSpanSeconds: stats.span,
      longestGapSeconds: stats.longestGap,
      projectedSampleStepMetres: step,
      shape: stats.shape,
      sensitivity: PreviewGridSensitivity.inspect(data, keepsBoundaries: stats.keepsBoundaries),
      issues: List.unmodifiable(_issues(stats, step, stats.shape)),
    );
  }

  static double _sampleStep(PreparedPreviewTrajectory data, {bool perpendicular = false}) {
    final geometry = data.plan.calibration.frameIdentity.geometry;
    final step = geometry?.reportedAspectSampleStep;
    if (step == null) throw const InvalidCalibration();
    final c = data.calibration;
    final x = perpendicular ? c.directionY.abs() : c.directionX.abs();
    final y = perpendicular ? c.directionX.abs() : c.directionY.abs();
    final projected = step.width * x + step.height * y;
    final metres = projected * c.metresPerPixel;
    if (!metres.isFinite || metres <= 0) throw const InvalidCalibration();
    return metres;
  }

  static Iterable<Duration> _excludedTimes(
    PreparedPreviewTrajectory data, List<int> retained,
  ) sync* {
    final included = retained.toSet();
    final points = data.plan.track.windowAcceptedPoints.toList();
    for (var i = 0; i < points.length; i++) {
      if (!included.contains(i)) yield points[i].timestamp;
    }
  }

  static List<PreviewQualityIssue> _issues(
    _RetainedStats stats, double step, PreviewRetainedShape? shape,
  ) => [
    if (stats.count < _minimum.minimumRealObservations) PreviewQualityIssue.tooFewRetained,
    if (!stats.hasMinimumSpan(_minimum.minimumWindow))
      PreviewQualityIssue.tooShort,
    if (!stats.keepsBoundaries) PreviewQualityIssue.boundaryRejected,
    if (stats.hasLongGap(PreviewTemplateTracker.maximumGap)) PreviewQualityIssue.longGap,
    if (stats.displacement <= 2 * step) PreviewQualityIssue.insufficientDisplacement,
    if (shape != null)
      ..._shapeIssues(shape, step, _sampleStep(stats.data, perpendicular: true)),
  ];

  // Draft side-on consistency warnings, not a validated uncertainty model.
  static List<PreviewQualityIssue> _shapeIssues(
    PreviewRetainedShape shape, double step, double perpendicularStep,
  ) => [
    if (shape.maximumBacktrackMetres > 2 * step) PreviewQualityIssue.directionReversal,
    if (shape.perpendicularSpanMetres > 2 * perpendicularStep) PreviewQualityIssue.sidewaysDeviation,
    if (shape.fitResidualMetres > 2 * step) PreviewQualityIssue.highFitResidual,
  ];
}

class _RetainedStats {
  _RetainedStats(this.data, this.indices)
    : shape = PreviewRetainedShape.inspect(data.trajectory, indices),
      _times = data.plan.track.windowAcceptedPoints.map((point) => point.nativeTime!).toList();

  final PreparedPreviewTrajectory data;
  final List<int> indices;
  final List<NativePresentationTime> _times;
  final PreviewRetainedShape? shape;

  int get count => indices.length;
  bool get keepsBoundaries => count >= 2 && indices.first == 0 &&
      indices.last == data.trajectory.seconds.length - 1;

  double get span => count < 2 ? 0 : _elapsed(0, count - 1);
  double get displacement => _difference(data.trajectory.metres).abs();

  double _difference(List<double> values) =>
      count < 2 ? 0 : values[indices.last] - values[indices.first];

  double _elapsed(int from, int to) =>
      _times[indices[to]].secondsSince(_times[indices[from]]);

  // Gate on exact rational PTS, not the lossy double display diagnostics.
  bool hasMinimumSpan(Duration minimum) => count >= 2 &&
      _times[indices.last].isAtLeastGapSince(_times[indices.first], minimum);

  bool hasLongGap(Duration maximum) {
    for (var i = 1; i < count; i++) {
      if (!_times[indices[i]].isWithinGapSince(_times[indices[i - 1]], maximum)) {
        return true;
      }
    }
    return false;
  }

  double get longestGap {
    var longest = 0.0;
    for (var i = 1; i < count; i++) {
      longest = math.max(longest, _elapsed(i - 1, i));
    }
    return longest;
  }
}
