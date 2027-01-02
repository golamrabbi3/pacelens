import 'dart:ui';

import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/preview_appearance_review.dart';
import 'package:pacelens/domain/entities/preview_frame_identity.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_attempt.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_report.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_proposal.dart';

import 'preview_fixture.dart';

PreviewFrameIdentity _frame(int micros, int cropLeft) {
  final frame = mappedPreviewFixture(actualTimestampUs: micros, cropLeft: cropLeft);
  return PreviewFrameIdentity(
    timestamp: frame.timestamp, width: frame.width, height: frame.height,
    pngSha256: frame.identity.pngSha256, geometry: frame.geometry,
    nativeTime: NativePresentationTime.fromPayload([micros, 1000000]),
  );
}

/// Synthetic execution rows; never device timing, tracker or human evidence.
PreviewSuggestionAttempt suggestionAttemptFixture(PreviewSuggestionOutcome outcome) =>
    PreviewSuggestionAttempt(
      seedFrame: _frame(8000, 0), seedPoint: const Offset(40.5, 20.5),
      requestedTime: const Duration(microseconds: 16000),
      requestedNativeTime: NativePresentationTime.fromPayload([2, 125]),
      outcome: outcome,
      targetFrame: switch (outcome) {
        PreviewSuggestionOutcome.proposed => _frame(16000, 0),
        PreviewSuggestionOutcome.interrupted => _frame(16000, 1),
        _ => null,
      },
      proposedPoint: outcome == PreviewSuggestionOutcome.proposed ? const Offset(41.5, 20.5) : null,
      appearanceEvidence: outcome == PreviewSuggestionOutcome.proposed ? const PreviewReciprocalEvidence(
        forwardCorrelation: 0.95, forwardMargin: 0.2,
        reverseCorrelation: 0.94, reverseMargin: 0.15, reverseResidualPixels: 1,
      ) : null,
      interruptionReason: outcome == PreviewSuggestionOutcome.interrupted
          ? PreviewTrackingInterruptionReason.incompatible : null,
    );

PreviewSuggestionReport suggestionReportFixture(List<PreviewSuggestionAttempt> attempts, {
  int omitted = 0, bool invalidated = false,
}) => PreviewSuggestionReport(
  metadata: previewMetadata(localSource: const LocalVideoStamp(
    resolvedPath: '/tmp/private-preview.mp4', size: 42, modifiedUs: 1, changedUs: 2,
  )),
  profileId: MeasurementProfileId.cricket, attempts: attempts,
  omittedCount: omitted, sourceInvalidated: invalidated,
);
