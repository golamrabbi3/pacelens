import 'frame_timing.dart';

enum LiveSpeedDirection { leftToRight, rightToLeft }

/// Actual observations bracketing a completed guide crossing. Neither
/// observation count nor bracket duration establishes sensor timing or identity.
class LiveGuideMeasurement {
  const LiveGuideMeasurement({
    required this.distanceMetres,
    required this.elapsed,
    required this.speedKph,
    required this.direction,
    required this.timingSource,
    required this.observationCount,
    required this.maximumObservationGap,
    required this.entryBracket,
    required this.exitBracket,
    required this.peakCoverage,
  });

  final double distanceMetres;
  final Duration elapsed;
  final double speedKph;
  final LiveSpeedDirection direction;
  final FrameTimestampSource timingSource;
  final int observationCount;
  final Duration maximumObservationGap;
  final Duration entryBracket;
  final Duration exitBracket;
  final double peakCoverage;

  /// Storage integrity only, not a validated measurement or accuracy gate.
  bool get isStructurallyValid =>
      distanceMetres.isFinite && distanceMetres > 0 &&
      speedKph.isFinite && speedKph > 0 &&
      elapsed > Duration.zero && observationCount >= 3 &&
      entryBracket > Duration.zero && exitBracket > Duration.zero &&
      maximumObservationGap >= entryBracket &&
      maximumObservationGap >= exitBracket &&
      peakCoverage.isFinite && peakCoverage >= 0 && peakCoverage <= 1;
}
