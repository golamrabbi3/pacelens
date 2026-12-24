import 'dart:ui';

import 'native_presentation_time.dart';
import 'preview_geometry.dart';

/// Conservative identity of one native preview response. Timestamp alone may
/// collide; a digest of the encoded PNG prevents silently reusing annotations
/// over different imagery. Geometry, when reported, must also match.
/// This is not a decoded frame index or timing proof.
class PreviewFrameIdentity {
  const PreviewFrameIdentity({
    required this.timestamp,
    required this.width,
    required this.height,
    required this.pngSha256,
    this.geometry,
    this.nativeTime,
  });

  final Duration timestamp;
  final int width;
  final int height;
  final String pngSha256;
  final PreviewGeometry? geometry;
  final NativePresentationTime? nativeTime;

  Size get size => Size(width.toDouble(), height.toDouble());

  /// Unknown/unknown remains compatible for preview-only annotation.
  bool hasSameRaster(PreviewFrameIdentity other) =>
      size == other.size && geometry == other.geometry;

  @override
  bool operator ==(Object other) =>
      other is PreviewFrameIdentity &&
      timestamp == other.timestamp &&
      nativeTime == other.nativeTime &&
      hasSameRaster(other) &&
      pngSha256 == other.pngSha256;

  @override
  int get hashCode => Object.hash(timestamp, width, height, pngSha256, geometry, nativeTime);
}
