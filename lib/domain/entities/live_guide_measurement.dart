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
}
