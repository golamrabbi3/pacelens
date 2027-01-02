import 'dart:ui';

import 'preview_frame_identity.dart';
import 'trajectory_timing_limits.dart';

/// Computed patch diagnostics from a successful forward/reverse search.
/// These scores are not probabilities or physical position accuracy.
class PreviewReciprocalEvidence {
  const PreviewReciprocalEvidence({
    required this.forwardCorrelation,
    required this.forwardMargin,
    required this.reverseCorrelation,
    required this.reverseMargin,
    required this.reverseResidualPixels,
  });

  // Contract of a successful reciprocalPatchV1 match, not confidence.
  static const minimumCorrelation = 0.85;
  static const minimumMargin = 0.08;
  static const maximumReverseResidualPixels = 2.0;
  static const maximumGap = TrajectoryTimingLimits.maximumAdjacentGap;

  final double forwardCorrelation;
  final double forwardMargin;
  final double reverseCorrelation;
  final double reverseMargin;
  final double reverseResidualPixels;

  bool get isFinite => forwardCorrelation.isFinite && forwardMargin.isFinite &&
      reverseCorrelation.isFinite && reverseMargin.isFinite &&
      reverseResidualPixels.isFinite && reverseResidualPixels >= 0;

  bool get isSuccessfulMatch =>
      isFinite &&
      forwardCorrelation >= minimumCorrelation && forwardCorrelation <= 1 &&
      reverseCorrelation >= minimumCorrelation && reverseCorrelation <= 1 &&
      forwardMargin >= minimumMargin && forwardMargin <= 2 &&
      reverseMargin >= minimumMargin && reverseMargin <= 2 &&
      reverseResidualPixels <= maximumReverseResidualPixels;
}

/// Snapshot of the actual proposal when a human saved a point. The seed
/// describes the original review, even if that earlier point is edited later.
class PreviewAppearanceReview {
  const PreviewAppearanceReview({
    required this.seedFrame,
    required this.seedPoint,
    required this.proposedPoint,
    required this.evidence,
  });

  final PreviewFrameIdentity seedFrame;
  final Offset seedPoint;
  final Offset proposedPoint;
  final PreviewReciprocalEvidence evidence;
}
