import 'dart:ui';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/services/preview_continuity_gate.dart';
import '../../domain/services/preview_template_tracker.dart';

/// Review-only position tied to the exact seed and target image.
class PreviewTrackingProposal {
  const PreviewTrackingProposal({
    required this.seed,
    required this.target,
    required this.point,
    this.continuity,
    this.appearanceEvidence,
    this.trackSnapshot,
  });

  final ManualPreviewPoint seed;
  final PreviewFrameIdentity target;
  final Offset point;
  final PreviewContinuityCheck? continuity;
  final PreviewReciprocalEvidence? appearanceEvidence;
  final PreviewTrack? trackSnapshot;

  /// Called only after the session/track/target freshness guard succeeds.
  ManualPreviewPoint recordReview(PreviewTrack track, ManualPreviewPoint reviewed) {
    if (!isCurrent(track, reviewed.frameIdentity)) {
      throw const FormatException('Proposal is no longer current.');
    }
    final evidence = appearanceEvidence;
    if (evidence == null) return reviewed;
    return reviewed.withAppearanceReview(seed: seed, target: target,
      proposedPoint: point, evidence: evidence);
  }

  bool isCurrent(PreviewTrack track, PreviewFrameIdentity? frame) =>
      frame == target &&
      (trackSnapshot == null || identical(track, trackSnapshot)) &&
      identical(track.forFrame(seed.frameIdentity), seed) &&
      track.atTimestamp(target.timestamp) == null &&
      track.gapAtTimestamp(target.timestamp) == null;
}

enum PreviewTrackingInterruptionReason {
  priorGap('The preceding sample is unresolved. Review this point manually before restarting assistance.'),
  priorUnverified('Earlier reviewed imagery or patch did not agree.'),
  incompatible('Preview geometry or timing changed.'),
  ambiguous('Multiple similar patches found.'),
  reverseUnverified('Patch could not be matched back uniquely.'),
  searchBoundary('Object may be outside the search region.'),
  appearanceUnverified('No reliable patch suggestion.'),
  movementConflict('Patch match conflicts with recent movement.'),
  movementUnverified('Recent movement evidence is incompatible.'),
  pixelsUnavailable('Preview pixels could not be checked.');

  const PreviewTrackingInterruptionReason(this.message);
  final String message;
}

/// A reciprocal appearance match rejected by the movement gate.
/// Retained for diagnostics only; never offered as a review point.
class PreviewContinuityVetoedMatch {
  const PreviewContinuityVetoedMatch(this.point, this.evidence);

  final Offset point;
  final PreviewReciprocalEvidence evidence;
}

/// A review interruption on real imagery, not an inferred position or proof
/// that an object is occluded. Never inserted into the measurement track.
class PreviewTrackingInterruption {
  const PreviewTrackingInterruption({
    required this.seed,
    required this.target,
    required this.trackSnapshot,
    required this.reason,
    this.vetoedMatch,
  });

  final ManualPreviewPoint seed;
  final PreviewFrameIdentity target;
  final PreviewTrack trackSnapshot;
  final PreviewTrackingInterruptionReason reason;
  final PreviewContinuityVetoedMatch? vetoedMatch;

  bool isCurrent(PreviewTrack track, PreviewFrameIdentity? frame) =>
      identical(track, trackSnapshot) && frame == target &&
      identical(track.forFrame(seed.frameIdentity), seed) &&
      track.atTimestamp(target.timestamp) == null &&
      track.gapAtTimestamp(target.timestamp) == null;
}

/// Immutable allowance for a human-reviewed sequence. Every continuation
/// requires a newly saved accepted point from the exact current proposal.
class PreviewAssistedReviewRun {
  const PreviewAssistedReviewRun._(this.track, this.remaining);
  static const maxSamples = 4;
  final PreviewTrack track;
  final int remaining;
  int get sampleNumber => maxSamples - remaining + 1;

  factory PreviewAssistedReviewRun.start(PreviewTrack track) =>
      PreviewAssistedReviewRun._(track, maxSamples);

  PreviewAssistedReviewRun? afterAccepted(PreviewTrackingProposal proposal,
      ManualPreviewPoint point, PreviewTrack updated) {
    if (remaining <= 1 || !identical(proposal.trackSnapshot, track) ||
        !proposal.isCurrent(track, point.frameIdentity) ||
        point.status != PreviewPointStatus.accepted ||
        !identical(updated.forFrame(point.frameIdentity), point)) return null;
    return PreviewAssistedReviewRun._(updated, remaining - 1);
  }
}
