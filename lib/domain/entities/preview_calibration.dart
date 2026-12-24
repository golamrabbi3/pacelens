import 'dart:ui';

import '../../core/math/calibration_math.dart';
import 'linear_calibration.dart';
import 'preview_frame_identity.dart';
import 'selected_video_frame.dart';
import 'video_frame.dart';

/// A session-local calibration in the upright preview raster, not the source
/// video pixel grid. Never pass this calibration to the speed estimator.
class PreviewCalibration {
  const PreviewCalibration._(
    this.videoUri,
    this.frameIdentity,
    this.calibration,
  );

  final Uri videoUri;
  final PreviewFrameIdentity frameIdentity;
  Duration get timestamp => frameIdentity.timestamp;
  Size get previewSize => frameIdentity.size;
  final LinearCalibration calibration;

  factory PreviewCalibration.create({
    required VideoMetadata metadata,
    required SelectedVideoFrame frame,
    required Offset pointA,
    required Offset pointB,
    required double knownDistanceMetres,
  }) {
    if (metadata.uri.scheme != 'file' || frame.timestamp >= metadata.duration) {
      throw const FormatException('Preview timestamp is outside the video.');
    }
    final size = Size(frame.width.toDouble(), frame.height.toDouble());
    final calibration = CalibrationMath.createLinear(
      pointA: pointA,
      pointB: pointB,
      knownDistanceMetres: knownDistanceMetres,
      frameSize: size,
    );
    return PreviewCalibration._(metadata.uri, frame.identity, calibration);
  }

  bool matches(VideoMetadata metadata, SelectedVideoFrame frame) =>
      videoUri == metadata.uri &&
      frameIdentity == frame.identity;
}
