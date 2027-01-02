import 'dart:convert';

import '../entities/manual_preview_point.dart';
import '../entities/measurement_profile.dart';
import '../entities/preview_archive_plan.dart';
import '../entities/preview_evidence_plan.dart';
import '../entities/preview_frame_identity.dart';
import 'json_result_report.dart';
import 'preview_evidence_verifier.dart';
import 'preview_grid_sensitivity.dart';
import 'preview_projected_rate.dart';
import 'preview_report_fields.dart';
import 'preview_scene_comparison.dart';
import 'preview_trajectory_preparation.dart';

/// Portable validation evidence, not a saved speed result. Compact JSON limits
/// overhead; the existing file exporter enforces its byte limit.
class PreviewValidationReport implements JsonResultReport {
  const PreviewValidationReport({
    required this.plan,
    required this.recheck,
    required this.profileId,
    required this.trajectoryStatus,
    required this.rate,
  });

  final PreviewEvidencePlan plan;
  final PreviewEvidenceResult recheck;
  final MeasurementProfileId profileId;
  final PreviewTrajectoryStatus? trajectoryStatus;
  final PreviewProjectedRate? rate;

  @override
  String toJson() => jsonEncode(_fields());

  /// Used by private staging only after all selected identities were captured,
  /// and by the archive writer to compare the staged report byte-for-byte.
  String toArchiveJson(PreviewArchivePlan archive) {
    if (!identical(archive.evidence, plan) ||
        (profileId == MeasurementProfileId.manual && archive.additionalFrames.isNotEmpty)) {
      throw StateError('Archive selection does not match the reviewed report.');
    }
    return jsonEncode({
      ..._fields(),
      if (archive.additionalFrames.isNotEmpty)
        'archiveAppearanceFrames': archive.additionalFrames.map(PreviewReportFields.previewIdentity).toList(),
    });
  }

  Map<String, Object?> _fields() {
    if (!recheck.matchesPlan(plan) || (rate != null && !rate!.matchesRecheck(recheck))) {
      throw StateError('Report evidence does not match the reviewed plan.');
    }
    return {
      'schemaVersion': 1, 'reportType': 'debugPreviewValidation',
      'experimental': true, 'physicalValidation': false,
      'profile': profileId.name, 'videoMetadata': PreviewReportFields.metadata(plan.metadata),
      'calibration': _calibration(), 'window': _window(),
      'acceptedPoints': plan.track.windowAcceptedPoints.map(_point).toList(),
      'appearanceReviews': _appearanceReviews(),
      'recheckedUniquePreviews': recheck.checked,
      'scene': _scene(recheck.scene), 'trajectory': _trajectory(),
    };
  }

  Map<String, Object?> _calibration() {
    final calibration = plan.calibration;
    return {
      ...PreviewReportFields.previewIdentity(calibration.frameIdentity),
      'pointA': PreviewReportFields.offset(calibration.calibration.pointA),
      'pointB': PreviewReportFields.offset(calibration.calibration.pointB),
      'knownDistanceMetres': calibration.calibration.knownDistanceMetres,
    };
  }

  Map<String, Object?> _window() => {
    'startUs': plan.track.window.start!.timestamp.inMicroseconds,
    'endUs': plan.track.window.end!.timestamp.inMicroseconds,
    'nonacceptedPointCount': plan.track.windowPoints.length - plan.track.windowAcceptedPoints.length,
    'unresolvedSampleCount': plan.track.windowGaps.length,
  };

  static Map<String, Object?> _point(ManualPreviewPoint point) => {
    ...PreviewReportFields.previewIdentity(point.frameIdentity),
    'previewPoint': PreviewReportFields.offset(point.imagePoint),
  };

  List<Map<String, Object?>> _appearanceReviews() {
    final rechecked = plan.frames.toSet();
    return plan.track.windowPoints.where((point) => point.appearanceReview != null)
        .map((point) => _appearanceReview(point, rechecked)).toList();
  }

  Map<String, Object?> _appearanceReview(ManualPreviewPoint point,
      Set<PreviewFrameIdentity> rechecked) {
    final review = point.appearanceReview!;
    return {
      'kind': 'reciprocalPatchV1',
      'target': PreviewReportFields.previewIdentity(point.frameIdentity),
      'seed': PreviewReportFields.previewIdentity(review.seedFrame),
      'seedPreviewPoint': PreviewReportFields.offset(review.seedPoint),
      'proposedPreviewPoint': PreviewReportFields.offset(review.proposedPoint),
      'reviewedPreviewPoint': PreviewReportFields.offset(point.imagePoint),
      'reviewStatus': point.status.name,
      'targetIncludedInRecheck': rechecked.contains(point.frameIdentity),
      'seedIncludedInRecheck': rechecked.contains(review.seedFrame),
      'reciprocal': PreviewReportFields.reciprocal(review.evidence),
    };
  }

  static Map<String, Object?>? _scene(PreviewSceneReport? scene) {
    if (scene == null) return null;
    final shift = scene.offsets?.largestShift;
    return {
      'status': scene.status.name, 'referencePatchCount': scene.referencePatchCount,
      'comparedFrames': scene.comparedFrames, 'maximumChangedPatches': scene.maximumChangedPatches,
      'worstTimeUs': scene.worstTime?.inMicroseconds,
      'coherentFrames': scene.offsets?.coherentFrames,
      'largestShiftPreviewPixels': shift == null ? null : [shift.$1, shift.$2],
      'largestShiftTimeUs': scene.offsets?.time?.inMicroseconds,
    };
  }

  Map<String, Object?> _trajectory() => {
    'preparationStatus': trajectoryStatus?.name,
    'rateStatus': rate?.status.name,
    'debugSignedProjectedMetresPerSecond': rate?.signedMetresPerSecond,
    'debugProjectedKph': rate?.magnitudeKph,
    'quality': rate == null ? null : _quality(rate!),
  };

  static Map<String, Object?> _quality(PreviewProjectedRate rate) {
    final q = rate.quality;
    return {
      'acceptedCount': q.acceptedCount, 'candidateCount': q.candidateCount,
      'retainedCount': q.retainedCount, 'retainedSpanSeconds': q.retainedSpanSeconds,
      'longestGapSeconds': q.longestGapSeconds, 'projectedSampleStepMetres': q.projectedSampleStepMetres,
      'excludedTimesUs': q.excludedTimes.map((time) => time.inMicroseconds).toList(),
      'issues': q.issues.map((issue) => issue.name).toList(),
      'shape': _shape(rate), 'oneBinEditScenario': _sensitivity(q.sensitivity),
    };
  }

  static Map<String, double>? _shape(PreviewProjectedRate rate) {
    final shape = rate.quality.shape;
    if (shape == null) return null;
    return {
      'maximumBacktrackMetres': shape.maximumBacktrackMetres,
      'perpendicularSpanMetres': shape.perpendicularSpanMetres,
      'fitResidualMetres': shape.fitResidualMetres,
    };
  }

  static Map<String, Object?> _sensitivity(PreviewGridSensitivity sensitivity) => {
    'calibrationEdits': sensitivity.calibrationEdits,
    'invalidCalibrationEdits': sensitivity.invalidCalibrationEdits,
    'scaleFactorRange': _range(sensitivity.scaleFactors),
    'signedEndpointMetresRange': _range(sensitivity.signedEndpointMetres),
  };

  static List<double>? _range(PreviewSensitivityRange? range) =>
      range == null ? null : [range.minimum, range.maximum];
}
