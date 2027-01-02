import 'dart:math' as math;

import 'calibrated_trajectory.dart';

/// Retained-point consistency in the calibrated plane, not speed or confidence.
class PreviewRetainedShape {
  const PreviewRetainedShape._({
    required this.maximumBacktrackMetres,
    required this.perpendicularSpanMetres,
    required this.fitResidualMetres,
  });

  final double maximumBacktrackMetres;
  final double perpendicularSpanMetres;
  final double fitResidualMetres;

  static PreviewRetainedShape? inspect(
    CalibratedTrajectory trajectory, List<int> retained,
  ) {
    if (retained.length < 2) return null;
    final fit = trajectory.fit(retained);
    final projected = retained.map((i) => trajectory.metres[i]);
    final perpendicular = retained.map((i) => trajectory.perpendicularMetres[i]);
    return PreviewRetainedShape._(
      maximumBacktrackMetres: _backtrack(projected),
      perpendicularSpanMetres: perpendicular.reduce(math.max) - perpendicular.reduce(math.min),
      fitResidualMetres: fit.residualMetres,
    );
  }

  // Normalize to the net direction; a reversal is measured from the most
  // advanced retained point, including cumulative backward steps.
  static double _backtrack(Iterable<double> values) {
    final direction = values.last < values.first ? -1.0 : 1.0;
    var furthest = direction * values.first;
    var maximum = 0.0;
    for (final value in values.skip(1)) {
      final progress = direction * value;
      furthest = math.max(furthest, progress);
      maximum = math.max(maximum, furthest - progress);
    }
    return maximum;
  }
}
