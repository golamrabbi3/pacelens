import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/storage/storage_providers.dart';
import '../../domain/entities/ball_observation.dart';
import '../../domain/entities/delivery_result_record.dart';
import '../../domain/entities/linear_calibration.dart';
import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/speed_analysis_result.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/entities/video_inspection_result.dart';
import '../../domain/services/speed_estimator.dart';
import '../../domain/services/synthetic_analysis_service.dart';

export '../../domain/entities/speed_analysis_result.dart';

class AnalysisWorkflowState {
  const AnalysisWorkflowState({
    this.metadata,
    this.calibration,
    this.previewCalibration,
    this.observations = const [],
    this.result,
    this.cameraMotionScore = 0,
    this.statusMessage = 'No analysis loaded.',
  });

  final VideoMetadata? metadata;
  final LinearCalibration? calibration;
  final PreviewCalibration? previewCalibration;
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
    List<BallObservation>? observations,
    SpeedAnalysisResult? result,
    double? cameraMotionScore,
    String? statusMessage,
  }) {
    return AnalysisWorkflowState(
      metadata: metadata ?? this.metadata,
      calibration: calibration ?? this.calibration,
      previewCalibration: previewCalibration ?? this.previewCalibration,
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

  void loadImportedVideo(VideoInspectionResult inspection) {
    state = AnalysisWorkflowState(
      metadata: inspection.metadata,
      cameraMotionScore: 0,
      statusMessage: inspection.isSupported
          ? 'Imported video metadata loaded.'
          : 'Imported video is not suitable for analysis.',
    );
  }

  bool storePreviewCalibration(
    VideoMetadata expectedMetadata,
    PreviewCalibration draft,
  ) {
    if (!identical(state.metadata, expectedMetadata) ||
        state.isSynthetic ||
        draft.videoUri != expectedMetadata.uri ||
        draft.timestamp >= expectedMetadata.duration) {
      return false;
    }
    state = state.copyWith(
      previewCalibration: draft,
      statusMessage: 'Preview calibration saved for this session.',
    );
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
