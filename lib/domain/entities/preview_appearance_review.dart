import 'dart:ui';

import 'preview_frame_identity.dart';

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

  final double forwardCorrelation;
  final double forwardMargin;
  final double reverseCorrelation;
  final double reverseMargin;
  final double reverseResidualPixels;

  bool get isFinite => forwardCorrelation.isFinite && forwardMargin.isFinite &&
      reverseCorrelation.isFinite && reverseMargin.isFinite &&
      reverseResidualPixels.isFinite && reverseResidualPixels >= 0;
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
