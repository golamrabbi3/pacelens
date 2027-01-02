import 'dart:ui';

import '../../core/errors/analysis_error.dart';
import '../../core/math/calibration_math.dart';
import '../entities/linear_calibration.dart';
import '../entities/manual_preview_point.dart';
import '../entities/native_presentation_time.dart';
import '../entities/preview_evidence_plan.dart';
import '../entities/preview_geometry.dart';
import '../entities/timed_image_point.dart';
import '../entities/video_timestamp_index.dart';
import 'calibrated_trajectory.dart';
import 'preview_evidence_verifier.dart';

enum PreviewTrajectoryStatus {
  recheckRequired,
  sourceStampRequired,
  timestampIndexRequired,
  nativeTimeMismatch,
  unsupportedGeometry,
  invalidMappedCoordinates,
  prepared,
}

/// Internal mathematical inputs only; not an approved speed result.
/// The original plan keeps point order, annotations and geometry auditable.
class PreparedPreviewTrajectory {
  const PreparedPreviewTrajectory._(this.plan, this.calibration, this.trajectory, this.candidateCount);

  final PreviewEvidencePlan plan;
  final LinearCalibration calibration;
  final CalibratedTrajectory trajectory;
  final int candidateCount;
}

class PreviewTrajectoryPreparation {
  const PreviewTrajectoryPreparation._(this.status, [this.data]);

  final PreviewTrajectoryStatus status;
  final PreparedPreviewTrajectory? data;

  /// Caller must supply the index from the current local preview session.
  /// Snapshot recheck and metadata agreement are not physical validation.
  static PreviewTrajectoryPreparation prepare({
    required PreviewEvidencePlan plan,
    required PreviewEvidenceResult recheck,
    required VideoTimestampIndex? index,
  }) {
    final failure = _inputFailure(plan, recheck, index);
    if (failure != null) return PreviewTrajectoryPreparation._(failure);
    try {
      final data = _map(plan, plan.calibration.frameIdentity.geometry!, index!);
      return PreviewTrajectoryPreparation._(PreviewTrajectoryStatus.prepared, data);
    } on AnalysisError {
      return const PreviewTrajectoryPreparation._(PreviewTrajectoryStatus.invalidMappedCoordinates);
    }
  }

  static PreviewTrajectoryStatus? _inputFailure(
    PreviewEvidencePlan plan, PreviewEvidenceResult recheck, VideoTimestampIndex? index,
  ) {
    if (!recheck.matchesPlan(plan)) return PreviewTrajectoryStatus.recheckRequired;
    if (plan.metadata.localSource == null) return PreviewTrajectoryStatus.sourceStampRequired;
    if (index == null) return PreviewTrajectoryStatus.timestampIndexRequired;
    if (!_matchesNativeTimes(plan, index)) return PreviewTrajectoryStatus.nativeTimeMismatch;
    if (plan.calibration.frameIdentity.geometry?.aspectEvidence.agreedRatio == null) {
      return PreviewTrajectoryStatus.unsupportedGeometry;
    }
    return null;
  }

  static bool _matchesNativeTimes(PreviewEvidencePlan plan, VideoTimestampIndex index) =>
      plan.frames.every((frame) =>
        frame.nativeTime != null && index.matchesCandidate(frame.timestamp, frame.nativeTime),
      );

  static PreparedPreviewTrajectory _map(
    PreviewEvidencePlan plan, PreviewGeometry geometry, VideoTimestampIndex index,
  ) {
    final calibration = _mapCalibration(plan.calibration.calibration, geometry);
    final points = plan.track.windowAcceptedPoints.map((point) =>
      _MappedPoint(point, _mapPoint(geometry, point.imagePoint)),
    ).toList();
    final trajectory = CalibratedTrajectory.fromNativePoints(points, calibration);
    final window = plan.track.window;
    final candidates = index.countBetween(window.start!.timestamp, window.end!.timestamp);
    return PreparedPreviewTrajectory._(plan, calibration, trajectory, candidates);
  }

  static LinearCalibration _mapCalibration(LinearCalibration preview, PreviewGeometry geometry) {
    final aspect = geometry.aspectEvidence.agreedRatio!.widthOverHeight;
    return CalibrationMath.createLinear(
      pointA: _mapPoint(geometry, preview.pointA),
      pointB: _mapPoint(geometry, preview.pointB),
      knownDistanceMetres: preview.knownDistanceMetres,
      frameSize: Size(geometry.decodedSize.width * aspect, geometry.decodedSize.height),
    );
  }

  static Offset _mapPoint(PreviewGeometry geometry, Offset point) {
    final mapped = geometry.reportedAspectSample(point);
    if (mapped == null || !mapped.isFinite) throw const InvalidCalibration();
    return mapped;
  }
}

/// Retains the native value without inventing an observation or confidence.
class _MappedPoint implements NativeTimedImagePoint {
  const _MappedPoint(this.source, this.imagePoint);

  final ManualPreviewPoint source;

  @override
  final Offset imagePoint;

  @override
  Duration get timestamp => source.timestamp;

  @override
  NativePresentationTime? get nativeTime => source.nativeTime;
}
