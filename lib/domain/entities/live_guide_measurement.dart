import '../../core/math/speed_units.dart';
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

  /// Arithmetic and storage integrity only, not a physical accuracy gate.
  bool get isStructurallyValid =>
      _validRate && _validBrackets && _validElapsedBounds &&
      peakCoverage.isFinite && peakCoverage >= 0 && peakCoverage <= 1;

  bool get _validRate {
    final expected = SpeedUnits.distanceOverDurationKph(distanceMetres, elapsed);
    if (expected == null || expected <= 0 || !speedKph.isFinite || speedKph <= 0) {
      return false;
    }
    // Relative arithmetic tolerance, not a confidence/accuracy interval.
    return (speedKph / expected - 1).abs() <= 1e-9;
  }

  bool get _validBrackets =>
      observationCount >= 3 && entryBracket > Duration.zero &&
      exitBracket > Duration.zero && maximumObservationGap >= entryBracket &&
      maximumObservationGap >= exitBracket;

  // First and last gaps may contribute only a partial interval. All
  // interior gaps contribute their entire positive microsecond durations.
  // Use exact integers so corrupted counts cannot wrap the upper bound.
  bool get _validElapsedBounds {
    final interiorCount = BigInt.from(observationCount - 3);
    final entry = BigInt.from(entryBracket.inMicroseconds);
    final exit = BigInt.from(exitBracket.inMicroseconds);
    final maximum = BigInt.from(maximumObservationGap.inMicroseconds);
    final maximumIsInterior = maximum > entry && maximum > exit;
    if (interiorCount == BigInt.zero && maximumIsInterior) return false;
    final lower = maximumIsInterior ? maximum + interiorCount - BigInt.one : interiorCount;
    final upper = entry + exit + interiorCount * maximum;
    final elapsedUs = BigInt.from(elapsed.inMicroseconds);
    return elapsedUs >= lower && elapsedUs <= upper;
  }
}
