import 'dart:math' as math;

import '../../core/errors/analysis_error.dart';
import '../../core/math/calibration_math.dart';
import '../../core/math/speed_units.dart';
import '../../core/math/statistics.dart';
import '../entities/ball_observation.dart';
import '../entities/linear_calibration.dart';
import '../entities/speed_analysis_result.dart';
import '../entities/trajectory_timing_limits.dart';
import '../entities/video_frame.dart';
import 'calibrated_trajectory.dart';

class SpeedEstimatorConfig {
  const SpeedEstimatorConfig({
    this.minimumWindow = const Duration(milliseconds: 30),
    this.preferredWindow = const Duration(milliseconds: 90),
    this.minimumRealObservations = 4,
    this.minimumConfidence = 0.45,
    this.maximumCameraMotionScore = 0.6,
  });

  final Duration minimumWindow;
  final Duration preferredWindow;
  final int minimumRealObservations;
  final double minimumConfidence;
  final double maximumCameraMotionScore;
}

class SpeedEstimator {
  const SpeedEstimator({this.config = const SpeedEstimatorConfig()});

  final SpeedEstimatorConfig config;

  SpeedAnalysisResult estimate({
    required LinearCalibration calibration,
    required List<BallObservation> observations,
    required VideoMetadata metadata,
    required double cameraMotionScore,
  }) {
    final failure = _inputFailure(calibration, metadata, cameraMotionScore);
    if (failure != null) return _failed(failure);
    final warnings = _initialWarnings(calibration, metadata, cameraMotionScore);
    final sorted = [...observations]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    _validateTimestamps(sorted, metadata.duration);
    final usable = sorted.where((point) => _isUsable(point, metadata)).toList();
    return _estimateUsable(
      usable, calibration, metadata, warnings, observations.length - usable.length,
    );
  }

  String? _inputFailure(
    LinearCalibration calibration, VideoMetadata metadata, double cameraMotionScore,
  ) {
    if (!_validConfidence(config.minimumConfidence) ||
        !_validConfidence(config.maximumCameraMotionScore)) {
      return 'Speed estimator confidence thresholds are invalid.';
    }
    if (!CalibrationMath.isValidLinear(calibration)) return 'Calibration is invalid.';
    if (!metadata.nominalFps.isFinite || metadata.nominalFps < 60 ||
        !metadata.hasStableTimestamps || metadata.duration <= Duration.zero) {
      return 'Video timestamps are not reliable enough.';
    }
    if (!cameraMotionScore.isFinite || cameraMotionScore < 0 ||
        cameraMotionScore > config.maximumCameraMotionScore) {
      return 'The phone moved during recording.';
    }
    return null;
  }

  List<AnalysisWarning> _initialWarnings(
    LinearCalibration calibration, VideoMetadata metadata, double cameraMotionScore,
  ) => [
    if (metadata.nominalFps < 120)
      const AnalysisWarning('120 FPS or higher is recommended.'),
    if (cameraMotionScore > 0.25)
      const AnalysisWarning('The phone moved during recording.'),
    if (calibration.confidence < 0.5)
      const AnalysisWarning('Use a longer calibration distance.'),
  ];

  SpeedAnalysisResult _estimateUsable(
    List<BallObservation> usable, LinearCalibration calibration,
    VideoMetadata metadata, List<AnalysisWarning> warnings, int rejected,
  ) {
    if (usable.length < config.minimumRealObservations || usable.length < 2) {
      return _failed(_tooFew, rejectedObservations: rejected);
    }
    try {
      return _fitTrajectory(usable, calibration, metadata, warnings, rejected);
    } on InvalidCalibration {
      return _failed(_invalidFit, rejectedObservations: rejected);
    }
  }

  static const _tooFew = 'The ball was tracked for too few frames.';
  static const _invalidFit = 'Calibrated trajectory could not produce a finite speed.';
  static const _longGap = 'The retained trajectory has an excessive timing gap.';

  SpeedAnalysisResult _fitTrajectory(
    List<BallObservation> usable, LinearCalibration calibration,
    VideoMetadata metadata, List<AnalysisWarning> warnings, int rejected,
  ) {
    final trajectory = CalibratedTrajectory.fromPoints(usable, calibration);
    final filtered = trajectory.filteredIndices();
    final rejectedTotal = rejected + usable.length - filtered.length;
    if (_hasLongGap(usable, filtered)) {
      return _failed(_longGap, rejectedObservations: rejectedTotal);
    }
    return _fitRetained(trajectory, usable, filtered, calibration, metadata, warnings, rejectedTotal);
  }

  SpeedAnalysisResult _fitRetained(
    CalibratedTrajectory trajectory, List<BallObservation> usable, List<int> filtered,
    LinearCalibration calibration, VideoMetadata metadata,
    List<AnalysisWarning> warnings, int rejectedTotal,
  ) {
    final release = _releaseWindow(usable, filtered);
    if (!_hasEnough(usable, release)) {
      return _failed(_tooFew, rejectedObservations: rejectedTotal);
    }
    if (_span(usable, filtered) < const Duration(milliseconds: 50)) {
      warnings.add(const AnalysisWarning(_tooFew));
    }
    warnings.addAll(_fitWarnings(trajectory, calibration, metadata, filtered.length));
    return _buildResult(
      trajectory.fit(release), trajectory.fit(filtered),
      metadata, warnings, filtered.length, rejectedTotal,
    );
  }

  bool _hasLongGap(List<BallObservation> usable, List<int> indices) {
    for (var i = 1; i < indices.length; i++) {
      final gap = usable[indices[i]].timestamp - usable[indices[i - 1]].timestamp;
      if (gap > TrajectoryTimingLimits.maximumAdjacentGap) return true;
    }
    return false;
  }

  Duration _span(List<BallObservation> usable, List<int> indices) =>
      usable[indices.last].timestamp - usable[indices.first].timestamp;

  bool _hasEnough(List<BallObservation> usable, List<int> indices) =>
      indices.length >= 2 &&
      indices.length >= config.minimumRealObservations &&
      _span(usable, indices) >= config.minimumWindow;

  List<int> _releaseWindow(List<BallObservation> usable, List<int> filtered) {
    if (filtered.isEmpty) return filtered;
    final release = filtered.where((index) {
      final elapsed = usable[index].timestamp - usable[filtered.first].timestamp;
      return elapsed <= config.preferredWindow || elapsed <= config.minimumWindow;
    }).toList();
    return _hasEnough(usable, release)
        ? release
        : filtered.take(math.min(filtered.length, 8)).toList();
  }

  List<AnalysisWarning> _fitWarnings(
    CalibratedTrajectory trajectory, LinearCalibration calibration,
    VideoMetadata metadata, int used,
  ) => [
    if (used < 6) const AnalysisWarning(_tooFew),
    if (trajectory.sidewaysResidualMetres >
        math.max(calibration.metresPerPixel * 2, trajectory.displacementMetres * 0.25))
      const AnalysisWarning('The camera should be positioned more side-on.'),
    if (metadata.isLikelyReencoded)
      const AnalysisWarning('The imported video may have been re-encoded.'),
    if (used < trajectory.seconds.length)
      const AnalysisWarning('Some tracking points were rejected as outliers.'),
  ];

  SpeedAnalysisResult _buildResult(
    CalibratedTrajectoryFit release, CalibratedTrajectoryFit average,
    VideoMetadata metadata, List<AnalysisWarning> warnings, int used, int rejected,
  ) {
    final releaseMps = release.signedMetresPerSecond.abs();
    final averageMps = average.signedMetresPerSecond.abs();
    final residual = average.residualMetres;
    final uncertainty = math.max(2.0, SpeedUnits.metresPerSecondToKph(residual * 18));
    final releaseKph = SpeedUnits.metresPerSecondToKph(releaseMps);
    final averageKph = SpeedUnits.metresPerSecondToKph(averageMps);
    if (!_finiteRange(releaseKph, averageKph, uncertainty)) {
      return _failed(_invalidFit, rejectedObservations: rejected);
    }
    return SpeedAnalysisResult(
      releaseSpeedKph: releaseKph,
      releaseSpeedMph: SpeedUnits.metresPerSecondToMph(releaseMps),
      averageSpeedKph: averageKph,
      averageSpeedMph: SpeedUnits.metresPerSecondToMph(averageMps),
      minimumLikelySpeedKph: math.max(0, releaseKph - uncertainty),
      maximumLikelySpeedKph: releaseKph + uncertainty,
      confidence: _confidenceFor(warnings, used, residual, metadata.nominalFps),
      observationsUsed: used,
      rejectedObservations: rejected,
      warnings: warnings,
    );
  }

  bool _finiteRange(double releaseKph, double averageKph, double uncertainty) =>
      releaseKph.isFinite && averageKph.isFinite && uncertainty.isFinite &&
      (releaseKph + uncertainty).isFinite;

  bool _isUsable(BallObservation observation, VideoMetadata metadata) {
    final point = observation.imagePoint;
    return observation.isAccepted &&
        observation.isReal &&
        !observation.isOccluded &&
        !observation.isUncertain &&
        _validConfidence(observation.confidence) &&
        observation.confidence >= config.minimumConfidence &&
        point.dx.isFinite && point.dy.isFinite &&
        point.dx >= 0 && point.dx < metadata.width &&
        point.dy >= 0 && point.dy < metadata.height;
  }

  bool _validConfidence(double value) =>
      value.isFinite && value >= 0 && value <= 1;

  void _validateTimestamps(List<BallObservation> observations, Duration duration) {
    Duration? previous;
    for (final observation in observations) {
      final time = observation.timestamp;
      if (time.isNegative || time >= duration ||
          (previous != null && time <= previous)) {
        throw const InvalidTimestamps();
      }
      previous = time;
    }
    _validateIntervalConsistency(observations);
  }

  void _validateIntervalConsistency(List<BallObservation> observations) {
    if (observations.length < 3) return;
    final intervals = List<double>.generate(observations.length - 1, (i) =>
      (observations[i + 1].timestamp - observations[i].timestamp).inMicroseconds.toDouble(),
    );
    final median = Statistics.median(intervals);
    final mad = Statistics.medianAbsoluteDeviation(intervals);
    if (median <= 0 || mad > median * 0.65) throw const InvalidTimestamps();
  }

  AnalysisConfidence _confidenceFor(
    List<AnalysisWarning> warnings,
    int observations,
    double residualMetres,
    double fps,
  ) {
    var score = 3;
    if (fps < 120) {
      score--;
    }
    if (observations < 8) {
      score--;
    }
    if (residualMetres > 0.12) {
      score--;
    }
    if (warnings.isNotEmpty) {
      score--;
    }
    if (score >= 3) {
      return AnalysisConfidence.high;
    }
    if (score == 2) {
      return AnalysisConfidence.medium;
    }
    return AnalysisConfidence.low;
  }

  SpeedAnalysisResult _failed(String warning, {int rejectedObservations = 0}) {
    return SpeedAnalysisResult(
      releaseSpeedKph: null,
      releaseSpeedMph: null,
      averageSpeedKph: null,
      averageSpeedMph: null,
      minimumLikelySpeedKph: null,
      maximumLikelySpeedKph: null,
      confidence: AnalysisConfidence.failed,
      observationsUsed: 0,
      rejectedObservations: rejectedObservations,
      warnings: [AnalysisWarning(warning)],
    );
  }
}
