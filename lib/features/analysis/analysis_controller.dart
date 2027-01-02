import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/storage/storage_providers.dart';
import '../../domain/entities/ball_observation.dart';
import '../../domain/entities/delivery_result_record.dart';
import '../../domain/entities/linear_calibration.dart';
import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/measurement_profile.dart';
import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/entities/speed_analysis_result.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/entities/video_timestamp_index.dart';
import '../../domain/entities/video_inspection_result.dart';
import '../../domain/services/speed_estimator.dart';
import '../../domain/services/synthetic_analysis_service.dart';

import '../measurement/measurement_profile_controller.dart';

export '../../domain/entities/speed_analysis_result.dart';

class AnalysisWorkflowState {
  const AnalysisWorkflowState({
    this.metadata,
    this.profileId = MeasurementProfileId.automatic,
    this.calibration,
    this.previewCalibration,
    this.previewTrack = const PreviewTrack.empty(),
    this.observations = const [],
    this.result,
    this.cameraMotionScore = 0,
    this.statusMessage = 'No analysis loaded.',
  });

  final VideoMetadata? metadata;
  final MeasurementProfileId profileId;
  final LinearCalibration? calibration;
  final PreviewCalibration? previewCalibration;
  final PreviewTrack previewTrack;
  final List<BallObservation> observations;
  final SpeedAnalysisResult? result;
  final double cameraMotionScore;
  final String statusMessage;

  bool get isSynthetic => metadata?.uri.scheme == 'synthetic';

  bool get canSave =>
      !isSynthetic &&
      result?.hasSpeed == true &&
      metadata != null &&
      calibration != null;

  AnalysisWorkflowState copyWith({
    VideoMetadata? metadata,
    LinearCalibration? calibration,
    PreviewCalibration? previewCalibration,
    PreviewTrack? previewTrack,
    List<BallObservation>? observations,
    SpeedAnalysisResult? result,
    double? cameraMotionScore,
    String? statusMessage,
  }) {
    return AnalysisWorkflowState(
      metadata: metadata ?? this.metadata,
      profileId: profileId,
      calibration: calibration ?? this.calibration,
      previewCalibration: previewCalibration ?? this.previewCalibration,
      previewTrack: previewTrack ?? this.previewTrack,
      observations: observations ?? this.observations,
      result: result ?? this.result,
      cameraMotionScore: cameraMotionScore ?? this.cameraMotionScore,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }
}

final analysisWorkflowProvider =
    NotifierProvider<AnalysisWorkflowController, AnalysisWorkflowState>(
      AnalysisWorkflowController.new,
    );

class AnalysisWorkflowController extends Notifier<AnalysisWorkflowState> {
  final _uuid = const Uuid();
  final _estimator = const SpeedEstimator();

  @override
  AnalysisWorkflowState build() => const AnalysisWorkflowState();

  void resetSynthetic({double metresPerSecond = 30}) {
    if (!kDebugMode) return;
    final fixture = const SyntheticAnalysisService().generate(
      metresPerSecond: metresPerSecond,
    );
    state = _syntheticState(fixture);
  }

  AnalysisWorkflowState _syntheticState(SyntheticAnalysisFixture fixture) {
    return AnalysisWorkflowState(
      metadata: fixture.metadata,
      calibration: fixture.calibration,
      observations: fixture.observations,
      result: _estimator.estimate(
        calibration: fixture.calibration,
        observations: fixture.observations,
        metadata: fixture.metadata,
        cameraMotionScore: 0.06,
      ),
      cameraMotionScore: 0.06,
      statusMessage: 'Synthetic debug analysis loaded.',
    );
  }

  void loadImportedVideo(VideoInspectionResult inspection, {MeasurementProfileId? profileId}) {
    state = AnalysisWorkflowState(
      metadata: inspection.metadata,
      profileId: profileId ?? ref.read(measurementProfileProvider).id,
      cameraMotionScore: 0,
      statusMessage: inspection.isSupported
          ? 'Imported video metadata loaded.'
          : 'Imported video is not suitable for analysis.',
    );
  }

  void clearImportedVideo(VideoMetadata expectedMetadata) {
    if (_isCurrentImport(expectedMetadata)) {
      state = const AnalysisWorkflowState();
    }
  }

  bool storePreviewCalibration(
    VideoMetadata expectedMetadata,
    PreviewCalibration draft,
  ) {
    if (!_isCurrentImport(expectedMetadata) ||
        draft.videoUri != expectedMetadata.uri ||
        draft.timestamp >= expectedMetadata.duration ||
        !state.previewTrack.acceptsRaster(draft.frameIdentity) ||
        state.previewTrack.conflicts(draft.frameIdentity)) {
      return false;
    }
    state = state.copyWith(
      previewCalibration: draft,
      statusMessage: 'Preview calibration saved for this session.',
    );
    return true;
  }

  bool _isCurrentImport(VideoMetadata metadata) =>
      identical(state.metadata, metadata) && metadata.uri.scheme == 'file';

  PreviewTrackWriteStatus storePreviewPoint(
    VideoMetadata expectedMetadata,
    ManualPreviewPoint point,
  ) {
    final status = _validatePreviewPoint(expectedMetadata, point);
    if (status != PreviewTrackWriteStatus.saved) return status;
    state = state.copyWith(previewTrack: state.previewTrack.upsert(point));
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrackWriteStatus _validatePreviewPoint(
    VideoMetadata metadata,
    ManualPreviewPoint point,
  ) {
    if (!_isCurrentImport(metadata) ||
        point.videoUri != metadata.uri ||
        point.timestamp >= metadata.duration) {
      return PreviewTrackWriteStatus.staleSession;
    }
    final calibration = state.previewCalibration;
    if (calibration == null) return PreviewTrackWriteStatus.calibrationRequired;
    final status = _validateFrameAgainstCalibration(calibration, point.frameIdentity);
    return status == PreviewTrackWriteStatus.saved ? state.previewTrack.validate(point) : status;
  }

  PreviewTrackWriteStatus _validateFrameAgainstCalibration(
    PreviewCalibration calibration, PreviewFrameIdentity frame,
  ) {
    if (!calibration.frameIdentity.hasSameRaster(frame)) {
      return PreviewTrackWriteStatus.incompatibleRaster;
    }
    if (calibration.timestamp == frame.timestamp &&
        calibration.frameIdentity != frame) {
      return PreviewTrackWriteStatus.timestampConflict;
    }
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrackWriteStatus storePreviewGap(VideoMetadata metadata, PreviewTrackGap gap) {
    final status = _validatePreviewGap(metadata, gap);
    if (status != PreviewTrackWriteStatus.saved) return status;
    state = state.copyWith(previewTrack: state.previewTrack.markGap(gap));
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrackWriteStatus _validatePreviewGap(VideoMetadata metadata, PreviewTrackGap gap) {
    if (!_isCurrentImport(metadata) || gap.videoUri != metadata.uri ||
        gap.timestamp.isNegative || gap.timestamp >= metadata.duration) {
      return PreviewTrackWriteStatus.staleSession;
    }
    final calibration = state.previewCalibration;
    if (calibration == null) return PreviewTrackWriteStatus.calibrationRequired;
    final status = _validateFrameAgainstCalibration(calibration, gap.frameIdentity);
    return status == PreviewTrackWriteStatus.saved ? state.previewTrack.validateGap(gap) : status;
  }

  bool rebindPreviewGap(VideoMetadata metadata, PreviewTrackGap expected,
      PreviewFrameIdentity replacement, VideoTimestampIndex index) {
    if (!_isCurrentImport(metadata) || expected.videoUri != metadata.uri ||
        replacement.timestamp.isNegative || replacement.timestamp >= metadata.duration) return false;
    final calibration = state.previewCalibration;
    final track = state.previewTrack;
    if (calibration == null ||
        _validateFrameAgainstCalibration(calibration, replacement) != PreviewTrackWriteStatus.saved ||
        !track.canRebindGap(expected, replacement, index)) return false;
    state = state.copyWith(previewTrack: track.rebindGap(expected, replacement, index));
    return true;
  }

  bool deletePreviewPoint(
    VideoMetadata expectedMetadata,
    PreviewFrameIdentity frame,
  ) {
    if (!_isCurrentImport(expectedMetadata)) return false;
    if (state.previewTrack.forFrame(frame) == null) return false;
    state = state.copyWith(previewTrack: state.previewTrack.remove(frame));
    return true;
  }

  bool selectPreviewBoundary(
    VideoMetadata expectedMetadata,
    PreviewFrameIdentity frame,
    MeasurementBoundary boundary,
  ) {
    if (!_isCurrentImport(expectedMetadata) || state.previewCalibration == null) {
      return false;
    }
    final track = state.previewTrack;
    if (!track.canSelectBoundary(frame, boundary)) return false;
    state = state.copyWith(previewTrack: track.selectBoundary(frame, boundary));
    return true;
  }

  bool clearPreviewWindow(VideoMetadata expectedMetadata) {
    if (!_isCurrentImport(expectedMetadata)) return false;
    state = state.copyWith(previewTrack: state.previewTrack.clearWindow());
    return true;
  }

  void updateCalibration(LinearCalibration calibration) {
    final metadata = state.metadata;
    if (metadata == null) {
      return;
    }
    final result = _estimate(calibration, state.observations, metadata);
    state = state.copyWith(
      calibration: calibration,
      result: result,
      statusMessage: 'Calibration updated.',
    );
  }

  void updateObservation(BallObservation observation) {
    final observations = state.observations.map((current) {
      return current.frameIndex == observation.frameIndex
          ? observation
          : current;
    }).toList()..sort((a, b) => a.frameIndex.compareTo(b.frameIndex));
    _setObservations(observations, 'Manual point updated.');
  }

  void deleteObservation(int frameIndex) {
    final observations = state.observations
        .where((observation) => observation.frameIndex != frameIndex)
        .toList();
    _setObservations(observations, 'Point deleted.');
  }

  void toggleAccepted(int frameIndex) {
    final observations = state.observations.map((observation) {
      if (observation.frameIndex != frameIndex) {
        return observation;
      }
      return observation.copyWith(isAccepted: !observation.isAccepted);
    }).toList();
    _setObservations(observations, 'Point acceptance changed.');
  }

  void toggleUncertain(int frameIndex) {
    final observations = state.observations.map((observation) {
      if (observation.frameIndex != frameIndex) {
        return observation;
      }
      return observation.copyWith(
        isUncertain: !observation.isUncertain,
        confidence: observation.isUncertain ? 0.85 : 0.45,
      );
    }).toList();
    _setObservations(observations, 'Point uncertainty changed.');
  }

  Future<bool> saveCurrentResult() async {
    if (!state.canSave) return false;
    final result = state.result;
    final metadata = state.metadata;
    final calibration = state.calibration;
    if (result == null || metadata == null || calibration == null) {
      return false;
    }
    await ref.read(appDatabaseProvider).saveResult(
      _resultRecord(result, metadata, calibration),
    );
    state = state.copyWith(statusMessage: 'Result saved locally.');
    return true;
  }

  DeliveryResultRecord _resultRecord(
    SpeedAnalysisResult result,
    VideoMetadata metadata,
    LinearCalibration calibration,
  ) {
    return DeliveryResultRecord(
      id: _uuid.v4(),
      createdAt: DateTime.now(),
      videoUri: metadata.uri,
      sourceFps: metadata.nominalFps,
      calibrationDistanceMetres: calibration.knownDistanceMetres,
      releaseSpeedKph: result.releaseSpeedKph,
      averageSpeedKph: result.averageSpeedKph,
      confidence: result.confidence,
      warnings: result.warnings.map((warning) => warning.message).toList(),
    );
  }

  void _setObservations(List<BallObservation> observations, String message) {
    final metadata = state.metadata;
    final calibration = state.calibration;
    if (metadata == null || calibration == null) {
      return;
    }
    final result = _estimate(calibration, observations, metadata);
    state = state.copyWith(
      observations: observations,
      result: result,
      statusMessage: message,
    );
  }

  SpeedAnalysisResult _estimate(
    LinearCalibration calibration,
    List<BallObservation> observations,
    VideoMetadata metadata,
  ) {
    try {
      return _estimator.estimate(
        calibration: calibration,
        observations: observations,
        metadata: metadata,
        cameraMotionScore: state.cameraMotionScore,
      );
    } catch (_) {
      return const SpeedAnalysisResult(
        releaseSpeedKph: null,
        releaseSpeedMph: null,
        averageSpeedKph: null,
        averageSpeedMph: null,
        minimumLikelySpeedKph: null,
        maximumLikelySpeedKph: null,
        confidence: AnalysisConfidence.failed,
        observationsUsed: 0,
        rejectedObservations: 0,
        warnings: [
          AnalysisWarning('Video timestamps are not reliable enough.'),
        ],
      );
    }
  }
}
