import 'dart:ui';

import '../../core/math/calibration_math.dart';
import 'linear_calibration.dart';
import 'selected_video_frame.dart';
import 'video_frame.dart';

/// A session-local calibration in the upright preview raster, not the source
/// video pixel grid. Never pass this calibration to the speed estimator.
class PreviewCalibration {
  const PreviewCalibration._(
    this.videoUri,
    this.timestamp,
    this.previewSize,
    this.calibration,
  );

  final Uri videoUri;
  final Duration timestamp;
  final Size previewSize;
  final LinearCalibration calibration;

  factory PreviewCalibration.create({
    required VideoMetadata metadata,
    required SelectedVideoFrame frame,
    required Offset pointA,
    required Offset pointB,
    required double knownDistanceMetres,
  }) {
    if (frame.timestamp >= metadata.duration) {
      throw const FormatException('Preview timestamp is outside the video.');
    }
    final size = Size(frame.width.toDouble(), frame.height.toDouble());
    final calibration = CalibrationMath.createLinear(
      pointA: pointA,
      pointB: pointB,
      knownDistanceMetres: knownDistanceMetres,
      frameSize: size,
    );
    return PreviewCalibration._(metadata.uri, frame.timestamp, size, calibration);
  }

  bool matches(VideoMetadata metadata, SelectedVideoFrame frame) =>
      videoUri == metadata.uri &&
      timestamp == frame.timestamp &&
      previewSize == Size(frame.width.toDouble(), frame.height.toDouble());
}
