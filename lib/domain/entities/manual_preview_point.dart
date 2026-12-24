import 'dart:ui';

import 'native_presentation_time.dart';
import 'preview_frame_identity.dart';
import 'selected_video_frame.dart';
import 'timed_image_point.dart';
import 'video_frame.dart';

/// A human review decision, not a numeric tracker confidence.
enum PreviewPointStatus { accepted, uncertain, rejected }

/// A point explicitly placed on actual preview imagery. No frame index,
/// physical speed or inferred confidence is attached.
class ManualPreviewPoint implements NativeTimedImagePoint {
  const ManualPreviewPoint._(
    this.videoUri,
    this.frameIdentity,
    this.imagePoint,
    this.status,
  );

  final Uri videoUri;
  final PreviewFrameIdentity frameIdentity;
  @override
  final Offset imagePoint;
  final PreviewPointStatus status;

  @override
  Duration get timestamp => frameIdentity.timestamp;

  @override
  NativePresentationTime? get nativeTime => frameIdentity.nativeTime;

  factory ManualPreviewPoint.create({
    required VideoMetadata metadata,
    required SelectedVideoFrame frame,
    required Offset imagePoint,
    required PreviewPointStatus status,
  }) {
    if (metadata.uri.scheme != 'file' || frame.timestamp >= metadata.duration) {
      throw const FormatException('Point is outside an imported video session.');
    }
    if (!_inside(imagePoint, frame)) {
      throw const FormatException('Point is outside the decoded preview.');
    }
    return ManualPreviewPoint._(metadata.uri, frame.identity, imagePoint, status);
  }

  static bool _inside(Offset point, SelectedVideoFrame frame) =>
      point.dx.isFinite &&
      point.dy.isFinite &&
      point.dx >= 0 &&
      point.dy >= 0 &&
      point.dx < frame.width &&
      point.dy < frame.height;
}
