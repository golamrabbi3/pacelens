import 'dart:math' as math;

import '../../core/errors/analysis_error.dart';
import '../entities/native_presentation_time.dart';
import 'preview_trajectory_preparation.dart';
import 'speed_estimator.dart';

enum PreviewQualityIssue {
  tooFewRetained,
  tooShort,
  boundaryRejected,
  longGap,
  insufficientDisplacement,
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
    required this.issues,
  });

  final int acceptedCount;
  final int candidateCount;
  final List<Duration> excludedTimes;
  int get retainedCount => acceptedCount - excludedTimes.length;
  final double retainedSpanSeconds;
  final double longestGapSeconds;
  final double projectedSampleStepMetres;
  final List<PreviewQualityIssue> issues;

  // Reuse the existing recorded estimator's minimum count/window policy;
  // the 100 ms gap cap matches the existing bounded tracking assistance.
  static const _minimum = SpeedEstimatorConfig();
  static const _maximumGapSeconds = 0.1;

  static PreviewTrajectoryQuality inspect(PreparedPreviewTrajectory data) {
    final step = _projectedStep(data);
    final retained = data.trajectory.filteredIndices(minimumResidualMetres: 2 * step);
    final stats = _RetainedStats(data, retained);
    return PreviewTrajectoryQuality._(
      acceptedCount: data.trajectory.seconds.length,
      candidateCount: data.candidateCount,
      excludedTimes: List.unmodifiable(_excludedTimes(data, retained)),
      retainedSpanSeconds: stats.span,
      longestGapSeconds: stats.longestGap,
      projectedSampleStepMetres: step,
      issues: List.unmodifiable(_issues(stats, step)),
    );
  }

  static double _projectedStep(PreparedPreviewTrajectory data) {
    final geometry = data.plan.calibration.frameIdentity.geometry;
    final step = geometry?.reportedAspectSampleStep;
    if (step == null) throw const InvalidCalibration();
    final c = data.calibration;
    final projected = step.width * c.directionX.abs() + step.height * c.directionY.abs();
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

  static List<PreviewQualityIssue> _issues(_RetainedStats stats, double step) => [
    if (stats.count < _minimum.minimumRealObservations) PreviewQualityIssue.tooFewRetained,
    if (stats.span < _minimum.minimumWindow.inMicroseconds / Duration.microsecondsPerSecond)
      PreviewQualityIssue.tooShort,
    if (!stats.keepsBoundaries) PreviewQualityIssue.boundaryRejected,
    if (stats.longestGap > _maximumGapSeconds) PreviewQualityIssue.longGap,
    if (stats.displacement <= 2 * step) PreviewQualityIssue.insufficientDisplacement,
  ];
}

class _RetainedStats {
  _RetainedStats(this.data, this.indices)
    : _times = data.plan.track.windowAcceptedPoints.map((point) => point.nativeTime!).toList();

  final PreparedPreviewTrajectory data;
  final List<int> indices;
  final List<NativePresentationTime> _times;

  int get count => indices.length;
  bool get keepsBoundaries => count >= 2 && indices.first == 0 &&
      indices.last == data.trajectory.seconds.length - 1;

  double get span => count < 2 ? 0 : _elapsed(0, count - 1);
  double get displacement => _difference(data.trajectory.metres).abs();

  double _difference(List<double> values) =>
      count < 2 ? 0 : values[indices.last] - values[indices.first];

  double _elapsed(int from, int to) =>
      _times[indices[to]].secondsSince(_times[indices[from]]);

  double get longestGap {
    var longest = 0.0;
    for (var i = 1; i < count; i++) {
      longest = math.max(longest, _elapsed(i - 1, i));
    }
    return longest;
  }
}
