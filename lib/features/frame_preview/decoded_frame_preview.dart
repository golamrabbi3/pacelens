import 'dart:ui' as ui;

import '../../domain/entities/selected_video_frame.dart';

/// Owns one decoded static image. No global Flutter image cache is involved.
class DecodedFramePreview {
  const DecodedFramePreview._(this.frame, this.image);

  final SelectedVideoFrame frame;
  final ui.Image image;

  static Future<DecodedFramePreview> decode(SelectedVideoFrame frame) async {
    final codec = await ui.instantiateImageCodec(frame.pngBytes);
    try {
      if (codec.frameCount != 1) {
        throw const FormatException('Expected a static preview image.');
      }
      final image = (await codec.getNextFrame()).image;
      if (image.width != frame.width || image.height != frame.height) {
        image.dispose();
        throw const FormatException('Decoded preview dimensions do not match.');
      }
      return DecodedFramePreview._(frame, image);
    } finally {
      codec.dispose();
    }
  }

  void dispose() => image.dispose();
}
