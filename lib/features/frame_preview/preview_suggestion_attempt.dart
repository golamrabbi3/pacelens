import 'dart:ui';

import '../../domain/entities/native_presentation_time.dart';
import '../../domain/entities/preview_appearance_review.dart';
import '../../domain/entities/preview_frame_identity.dart';
import 'preview_tracking_proposal.dart';

enum PreviewSuggestionOutcome {
  proposed, interrupted, unavailable, cancelled, abandoned, sourceInvalidated,
}

/// Terminal execution evidence, not a review decision or a measurement.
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
}

/// Session-local prefix of completed attempts. Keep the first records and
/// count omissions rather than silently overwrite earlier failed attempts.
class PreviewSuggestionLedger {
  static const capacity = 256;
  final _attempts = <PreviewSuggestionAttempt>[];
  int _omittedCount = 0;

  List<PreviewSuggestionAttempt> get attempts => List.unmodifiable(_attempts);
  int get omittedCount => _omittedCount;

  void record(PreviewSuggestionAttempt attempt) {
    if (_attempts.length == capacity) {
      _omittedCount++;
      return;
    }
    _attempts.add(attempt);
  }
}
