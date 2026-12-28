import 'dart:ui';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/native_presentation_time.dart';
import '../../domain/entities/preview_appearance_review.dart';
import '../../domain/entities/preview_frame_identity.dart';
import 'preview_tracking_proposal.dart';

enum PreviewSuggestionOutcome {
  proposed, interrupted, unavailable, cancelled, abandoned, sourceInvalidated,
}

enum PreviewSuggestionReviewKind { proposalPoint, manualPoint, motionPoint, unresolved }

/// First successfully saved review while the originating execution is current.
/// No URI, track, timestamps or inference from navigation/discard.
class PreviewSuggestionDisposition {
  PreviewSuggestionDisposition.point(this.kind, ManualPreviewPoint saved)
      : assert(kind != PreviewSuggestionReviewKind.unresolved),
        status = saved.status, point = saved.imagePoint;

  const PreviewSuggestionDisposition.unresolved()
      : kind = PreviewSuggestionReviewKind.unresolved, status = null, point = null;

  final PreviewSuggestionReviewKind kind;
  final PreviewPointStatus? status;
  final Offset? point;
}

/// Terminal execution evidence plus an optional first explicit saved review.
/// Indexed request time is separate from the actual retained preview identity.
class PreviewSuggestionAttempt {
  const PreviewSuggestionAttempt({
    required this.seedFrame,
    required this.seedPoint,
    required this.requestedTime,
    required this.requestedNativeTime,
    required this.outcome,
    this.targetFrame,
    this.proposedPoint,
    this.appearanceEvidence,
    this.interruptionReason,
    this.vetoedMatch,
    this.disposition,
  });

  final PreviewFrameIdentity seedFrame;
  final Offset seedPoint;
  final Duration requestedTime;
  final NativePresentationTime requestedNativeTime;
  final PreviewSuggestionOutcome outcome;
  final PreviewFrameIdentity? targetFrame;
  final Offset? proposedPoint;
  final PreviewReciprocalEvidence? appearanceEvidence;
  final PreviewTrackingInterruptionReason? interruptionReason;
  final PreviewContinuityVetoedMatch? vetoedMatch;
  final PreviewSuggestionDisposition? disposition;

  PreviewSuggestionAttempt withDisposition(PreviewSuggestionDisposition saved) =>
      PreviewSuggestionAttempt(
        seedFrame: seedFrame, seedPoint: seedPoint, requestedTime: requestedTime,
        requestedNativeTime: requestedNativeTime, outcome: outcome,
        targetFrame: targetFrame, proposedPoint: proposedPoint,
        appearanceEvidence: appearanceEvidence, interruptionReason: interruptionReason,
        vetoedMatch: vetoedMatch, disposition: saved,
      );
}

/// Session-local prefix of completed attempts. Keep the first records and
/// count omissions rather than silently overwrite earlier failed attempts.
class PreviewSuggestionLedger {
  static const capacity = 256;
  final _attempts = <PreviewSuggestionAttempt>[];
  int _omittedCount = 0;

  List<PreviewSuggestionAttempt> get attempts => List.unmodifiable(_attempts);
  int get omittedCount => _omittedCount;

  int? record(PreviewSuggestionAttempt attempt) {
    if (_attempts.length == capacity) {
      _omittedCount++;
      return null;
    }
    _attempts.add(attempt);
    return _attempts.length - 1;
  }

  void recordDisposition(int index, PreviewSuggestionDisposition saved) {
    final attempt = _attempts[index];
    if (attempt.disposition != null || attempt.targetFrame == null ||
        (attempt.outcome != PreviewSuggestionOutcome.proposed &&
         attempt.outcome != PreviewSuggestionOutcome.interrupted)) return;
    if (saved.kind == PreviewSuggestionReviewKind.proposalPoint &&
        attempt.outcome != PreviewSuggestionOutcome.proposed) return;
    _attempts[index] = attempt.withDisposition(saved);
  }
}
