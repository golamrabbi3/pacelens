import 'dart:ui';

import '../entities/native_presentation_time.dart';
import '../entities/preview_appearance_review.dart';
import '../entities/preview_frame_identity.dart';
import '../entities/preview_geometry.dart';
import '../entities/preview_pixel_aspect.dart';
import '../entities/video_frame.dart';

/// Common versioned preview-report field encoders. No paths or image bytes.
abstract final class PreviewReportFields {
  static Map<String, Object?> metadata(VideoMetadata metadata) => {
    'width': metadata.width, 'height': metadata.height,
    'durationUs': metadata.duration.inMicroseconds,
    'nominalFps': metadata.nominalFps.isFinite ? metadata.nominalFps : null,
    'stableTimestampMetadata': metadata.hasStableTimestamps,
    'likelyReencoded': metadata.isLikelyReencoded,
    'localSourceStampPresent': metadata.localSource != null,
  };

  static Map<String, Object?> identity(PreviewFrameIdentity identity) => {
    'timestampUs': identity.timestamp.inMicroseconds,
    'nativePts': nativePts(identity.nativeTime),
    'previewPngSha256': identity.pngSha256,
  };

  static Map<String, Object?> previewIdentity(PreviewFrameIdentity frame) => {
    ...identity(frame),
    'previewSize': [frame.width, frame.height],
    'geometry': geometry(frame.geometry),
  };

  // Decimal string preserves exact Int64 PTS in JSON readers using doubles.
  static List<Object>? nativePts(NativePresentationTime? time) =>
      time == null ? null : [time.value.toString(), time.timescale];

  static Map<String, double> reciprocal(PreviewReciprocalEvidence evidence) => {
    'forwardCorrelation': evidence.forwardCorrelation,
    'forwardMargin': evidence.forwardMargin,
    'reverseCorrelation': evidence.reverseCorrelation,
    'reverseMargin': evidence.reverseMargin,
    'reverseResidualPixels': evidence.reverseResidualPixels,
  };

  static List<double> offset(Offset point) => [point.dx, point.dy];

  static Map<String, Object?>? geometry(PreviewGeometry? geometry) {
    if (geometry == null) return null;
    return {
      'kind': geometry.kind,
      'decodedSize': [geometry.decodedSize.width, geometry.decodedSize.height],
      'cropLTWH': [geometry.crop.left, geometry.crop.top, geometry.crop.width, geometry.crop.height],
      'sampleSize': [geometry.sampleSize.width, geometry.sampleSize.height],
      'rotationDegrees': geometry.rotationDegrees,
      'trackPixelAspect': _aspect(geometry.aspectEvidence.track),
      'decoderPixelAspect': _aspect(geometry.aspectEvidence.decoder),
      'decoderColorRange': geometry.decoderColorRange?.name,
      'rendererColor': _rendererColor(geometry.rendererColor),
    };
  }

  static Map<String, String>? _rendererColor(PreviewRendererColor? color) =>
      color == null ? null : {
        'matrix': color.matrix.name,
        'matrixSource': color.matrixSource.name,
        'range': color.range.name,
      };

  static List<int>? _aspect(PreviewPixelAspect? aspect) =>
      aspect == null ? null : [aspect.width, aspect.height];
}
