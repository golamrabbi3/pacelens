import 'dart:convert';

import '../../domain/entities/measurement_profile.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/services/json_result_report.dart';
import '../../domain/services/preview_report_fields.dart';
import 'frame_preview_session.dart';
import 'preview_suggestion_attempt.dart';
import 'preview_tracking_proposal.dart';

/// Snapshot of execution evidence, independent of calibration, measurement
/// windows, saved decisions and successful imagery rechecks.
class PreviewSuggestionReport implements JsonResultReport {
  PreviewSuggestionReport({
    required VideoMetadata metadata,
    required this.profileId,
    required List<PreviewSuggestionAttempt> attempts,
    required this.omittedCount,
    required this.sourceInvalidated,
  }) : _metadata = PreviewReportFields.metadata(metadata),
       attempts = List.unmodifiable(_bounded(attempts, omittedCount));

  final Map<String, Object?> _metadata;
  final MeasurementProfileId profileId;
  final List<PreviewSuggestionAttempt> attempts;
  final int omittedCount;
  final bool sourceInvalidated;

  static List<PreviewSuggestionAttempt> _bounded(List<PreviewSuggestionAttempt> attempts, int omitted) {
    if (attempts.isEmpty || attempts.length > PreviewSuggestionLedger.capacity ||
        omitted < 0 || (omitted > 0 && attempts.length != PreviewSuggestionLedger.capacity)) {
      throw ArgumentError('Invalid suggestion ledger snapshot.');
    }
    return attempts;
  }

  static PreviewSuggestionReport? capture(FramePreviewSession session) {
    if (session.isBusy) return null;
    final attempts = session.suggestionAttempts;
    if (attempts.isEmpty) return null;
    return PreviewSuggestionReport(
      metadata: session.metadata, profileId: session.profileId,
      attempts: attempts, omittedCount: session.omittedSuggestionAttempts,
      sourceInvalidated: session.isSourceInvalidated,
    );
  }

  @override
  String toJson() => jsonEncode({
    'schemaVersion': 3, 'reportType': 'debugPreviewSuggestionAttempts',
    'experimental': true, 'physicalValidation': false,
    'profile': profileId.name, 'videoMetadata': _metadata,
    'sourceInvalidatedAtSnapshot': sourceInvalidated,
    'ledger': _ledger(), 'attempts': attempts.map(_attempt).toList(),
  });

  Map<String, Object?> _ledger() => {
    'capacity': PreviewSuggestionLedger.capacity,
    'retainedCount': attempts.length, 'omittedCount': omittedCount,
    'allCompletedStartedAttemptsRetained': omittedCount == 0,
    'humanDispositionsIncluded': true, 'continuityVetoedMatchesIncluded': true,
  };

  static Map<String, Object?> _attempt(PreviewSuggestionAttempt attempt) => {
    'kind': 'reciprocalPatchV1',
    'seed': _frame(attempt.seedFrame),
    'seedPreviewPoint': PreviewReportFields.offset(attempt.seedPoint),
    'requestedTimestampUs': attempt.requestedTime.inMicroseconds,
    'requestedNativePts': PreviewReportFields.nativePts(attempt.requestedNativeTime),
    'outcome': attempt.outcome.name,
    'target': attempt.targetFrame == null ? null : _frame(attempt.targetFrame!),
    'proposedPreviewPoint': attempt.proposedPoint == null ? null :
        PreviewReportFields.offset(attempt.proposedPoint!),
    'reciprocal': attempt.appearanceEvidence == null ? null :
        PreviewReportFields.reciprocal(attempt.appearanceEvidence!),
    'interruptionReason': attempt.interruptionReason?.name,
    'continuityVetoedMatch': _vetoedMatch(attempt.vetoedMatch),
    'humanDisposition': _disposition(attempt.disposition),
  };

  static Map<String, Object?>? _disposition(PreviewSuggestionDisposition? saved) =>
      saved == null ? null : {
        'kind': saved.kind.name, 'status': saved.status?.name,
        'previewPoint': saved.point == null ? null : PreviewReportFields.offset(saved.point!),
      };

  static Map<String, Object?>? _vetoedMatch(PreviewContinuityVetoedMatch? match) =>
      match == null ? null : {
        'previewPoint': PreviewReportFields.offset(match.point),
        'reciprocal': PreviewReportFields.reciprocal(match.evidence),
      };

  static Map<String, Object?> _frame(PreviewFrameIdentity frame) => {
    ...PreviewReportFields.identity(frame),
    'previewSize': [frame.width, frame.height],
    'geometry': PreviewReportFields.geometry(frame.geometry),
  };
}
