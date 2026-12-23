import 'dart:ui';

/// Conservative identity of one native preview response. Timestamp alone may
/// collide; a digest of the encoded PNG prevents silently reusing annotations
/// over different imagery. This is not a decoded frame index or timing proof.
class PreviewFrameIdentity {
  const PreviewFrameIdentity({
    required this.timestamp,
    required this.width,
    required this.height,
    required this.pngSha256,
  });

  final Duration timestamp;
  final int width;
  final int height;
  final String pngSha256;

  Size get size => Size(width.toDouble(), height.toDouble());

  @override
  bool operator ==(Object other) =>
      other is PreviewFrameIdentity &&
      timestamp == other.timestamp &&
      width == other.width &&
      height == other.height &&
      pngSha256 == other.pngSha256;

  @override
  int get hashCode => Object.hash(timestamp, width, height, pngSha256);
}
