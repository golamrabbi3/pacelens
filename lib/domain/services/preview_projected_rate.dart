import '../../core/math/speed_units.dart';
import 'preview_evidence_verifier.dart';
import 'preview_scene_comparison.dart';
import 'preview_trajectory_preparation.dart';
import 'preview_trajectory_quality.dart';

enum PreviewProjectedRateStatus {
  recheckRequired,
  timingMetadataUnsupported,
  incompleteReview,
  mathematicalIssues,
  ambiguousDisplacement,
  sceneUnverified,
  available,
}

/// Debug mathematical diagnostic only, never a physical or release speed.
/// No fabricated confidence or camera-motion score is supplied to the fit.
class PreviewProjectedRate {
  const PreviewProjectedRate._(this._recheck, this.quality, this.status, [this.signedMetresPerSecond]);

  final PreviewEvidenceResult _recheck;

  bool matchesRecheck(PreviewEvidenceResult recheck) => identical(_recheck, recheck);

  final PreviewTrajectoryQuality quality;
  final PreviewProjectedRateStatus status;
  final double? signedMetresPerSecond;

  double? get magnitudeKph {
    final rate = signedMetresPerSecond;
    return rate == null ? null : SpeedUnits.metresPerSecondToKph(rate.abs());
  }

  static PreviewProjectedRate inspect({
    required PreparedPreviewTrajectory data,
    required PreviewEvidenceResult recheck,
  }) {
    final quality = PreviewTrajectoryQuality.inspect(data);
    final failure = _failure(data, recheck, quality);
    if (failure != null) return PreviewProjectedRate._(recheck, quality, failure);
    final trajectory = data.trajectory;
    final fit = trajectory.fit(List.generate(quality.acceptedCount, (i) => i));
    final rate = fit.signedMetresPerSecond;
    if (!rate.isFinite || !SpeedUnits.metresPerSecondToKph(rate.abs()).isFinite ||
        rate.sign != quality.sensitivity.signedEndpointMetres!.minimum.sign) {
      return PreviewProjectedRate._(recheck, quality, PreviewProjectedRateStatus.ambiguousDisplacement);
    }
    return PreviewProjectedRate._(recheck, quality, PreviewProjectedRateStatus.available, rate);
  }

  static PreviewProjectedRateStatus? _failure(
    PreparedPreviewTrajectory data, PreviewEvidenceResult recheck, PreviewTrajectoryQuality quality,
  ) {
    if (!recheck.matchesPlan(data.plan)) return PreviewProjectedRateStatus.recheckRequired;
    final metadata = data.plan.metadata;
    if (!metadata.hasStableTimestamps || metadata.isLikelyReencoded) {
      return PreviewProjectedRateStatus.timingMetadataUnsupported;
    }
    if (!_completeReview(data, quality)) return PreviewProjectedRateStatus.incompleteReview;
    if (quality.issues.isNotEmpty) return PreviewProjectedRateStatus.mathematicalIssues;
    if (!_directionResolved(quality)) return PreviewProjectedRateStatus.ambiguousDisplacement;
    if (!_sceneAgrees(recheck.scene, data.plan.frames.length - 1)) {
      return PreviewProjectedRateStatus.sceneUnverified;
    }
    return null;
  }

  static bool _completeReview(PreparedPreviewTrajectory data, PreviewTrajectoryQuality quality) =>
      quality.acceptedCount == quality.candidateCount &&
      quality.retainedCount == quality.acceptedCount &&
      data.plan.track.windowPoints.length == quality.acceptedCount;

  static bool _directionResolved(PreviewTrajectoryQuality quality) {
    final sensitivity = quality.sensitivity;
    final range = sensitivity.signedEndpointMetres;
    return sensitivity.invalidCalibrationEdits == 0 && range != null &&
        (range.minimum > 0 || range.maximum < 0);
  }

  // Require positive zero-offset evidence for every comparison, not merely
  // absence of a detected shift. This is conservative, not camera validation.
  static bool _sceneAgrees(PreviewSceneReport? scene, int expected) =>
      scene != null && scene.status == PreviewSceneStatus.compared &&
      scene.comparedFrames == expected &&
      scene.maximumChangedPatches == 0 &&
      scene.offsets?.coherentFrames == expected &&
      scene.offsets?.largestShift == (0, 0);
}
