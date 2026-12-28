import 'dart:convert';
import 'dart:ui';

import '../entities/manual_preview_point.dart';
import '../entities/measurement_profile.dart';
import '../entities/preview_appearance_review.dart';
import '../entities/preview_evidence_plan.dart';
import '../entities/preview_frame_identity.dart';
import '../entities/preview_geometry.dart';
import '../entities/preview_pixel_aspect.dart';
import 'json_result_report.dart';
import 'preview_evidence_verifier.dart';
import 'preview_grid_sensitivity.dart';
import 'preview_projected_rate.dart';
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
  String toJson() {
    if (!recheck.matchesPlan(plan) || (rate != null && !rate!.matchesRecheck(recheck))) {
      throw StateError('Report evidence does not match the reviewed plan.');
    }
    return jsonEncode({
      'schemaVersion': 1, 'reportType': 'debugPreviewValidation',
      'experimental': true, 'physicalValidation': false,
      'profile': profileId.name, 'videoMetadata': _metadata(),
      'calibration': _calibration(), 'window': _window(),
      'acceptedPoints': plan.track.windowAcceptedPoints.map(_point).toList(),
      'appearanceReviews': _appearanceReviews(),
      'recheckedUniquePreviews': recheck.checked,
      'scene': _scene(recheck.scene), 'trajectory': _trajectory(),
    });
  }

  Map<String, Object?> _metadata() => {
    'width': plan.metadata.width, 'height': plan.metadata.height,
    'durationUs': plan.metadata.duration.inMicroseconds,
    'nominalFps': plan.metadata.nominalFps.isFinite ? plan.metadata.nominalFps : null,
    'stableTimestampMetadata': plan.metadata.hasStableTimestamps,
    'likelyReencoded': plan.metadata.isLikelyReencoded,
    'localSourceStampPresent': plan.metadata.localSource != null,
  };

  Map<String, Object?> _calibration() {
    final calibration = plan.calibration;
    return {
      ..._identity(calibration.frameIdentity),
      'previewSize': [calibration.frameIdentity.width, calibration.frameIdentity.height],
      'geometry': _geometry(calibration.frameIdentity.geometry),
      'pointA': _offset(calibration.calibration.pointA),
      'pointB': _offset(calibration.calibration.pointB),
      'knownDistanceMetres': calibration.calibration.knownDistanceMetres,
    };
  }

  Map<String, Object?> _window() => {
    'startUs': plan.track.window.start!.timestamp.inMicroseconds,
    'endUs': plan.track.window.end!.timestamp.inMicroseconds,
    'nonacceptedPointCount': plan.track.windowPoints.length - plan.track.windowAcceptedPoints.length,
    'unresolvedSampleCount': plan.track.windowGaps.length,
  };

  static Map<String, Object?> _identity(PreviewFrameIdentity identity) => {
    'timestampUs': identity.timestamp.inMicroseconds,
    // Decimal string preserves exact Int64 PTS in JSON readers using doubles.
    'nativePts': identity.nativeTime == null ? null :
        [identity.nativeTime!.value.toString(), identity.nativeTime!.timescale],
    'previewPngSha256': identity.pngSha256,
  };

  static Map<String, Object?> _point(ManualPreviewPoint point) => {
    ..._identity(point.frameIdentity), 'previewPoint': _offset(point.imagePoint),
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
      'target': _identity(point.frameIdentity),
      'seed': _identity(review.seedFrame),
      'seedPreviewPoint': _offset(review.seedPoint),
      'proposedPreviewPoint': _offset(review.proposedPoint),
      'reviewedPreviewPoint': _offset(point.imagePoint),
      'reviewStatus': point.status.name,
      'targetIncludedInRecheck': rechecked.contains(point.frameIdentity),
      'seedIncludedInRecheck': rechecked.contains(review.seedFrame),
      'reciprocal': _reciprocal(review.evidence),
    };
  }

  static Map<String, double> _reciprocal(PreviewReciprocalEvidence evidence) => {
    'forwardCorrelation': evidence.forwardCorrelation,
    'forwardMargin': evidence.forwardMargin,
    'reverseCorrelation': evidence.reverseCorrelation,
    'reverseMargin': evidence.reverseMargin,
    'reverseResidualPixels': evidence.reverseResidualPixels,
  };

  static List<double> _offset(Offset point) => [point.dx, point.dy];

  static Map<String, Object?>? _geometry(PreviewGeometry? geometry) {
    if (geometry == null) return null;
    return {
      'kind': geometry.kind,
      'decodedSize': [geometry.decodedSize.width, geometry.decodedSize.height],
      'cropLTWH': [geometry.crop.left, geometry.crop.top, geometry.crop.width, geometry.crop.height],
      'sampleSize': [geometry.sampleSize.width, geometry.sampleSize.height],
      'rotationDegrees': geometry.rotationDegrees,
      'trackPixelAspect': _aspect(geometry.aspectEvidence.track),
      'decoderPixelAspect': _aspect(geometry.aspectEvidence.decoder),
    };
  }

  static List<int>? _aspect(PreviewPixelAspect? aspect) =>
      aspect == null ? null : [aspect.width, aspect.height];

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
