import 'dart:typed_data';

import 'preview_frame_identity.dart';
import 'selected_video_frame.dart';

/// Bounded grayscale pixels from one decoded preview. No full source raster.
class PreviewLumaFrame {
  PreviewLumaFrame._(this.identity, this._values);

  final PreviewFrameIdentity identity;
  final Uint8List _values;

  int get width => identity.width;
  int get height => identity.height;

  factory PreviewLumaFrame.fromRgba(PreviewFrameIdentity identity, ByteData rgba) {
    final count = identity.width * identity.height;
    if (!_validDimensions(identity) || rgba.lengthInBytes != count * 4) {
      throw const FormatException('Invalid preview pixel buffer.');
    }
    final pixels = Uint8List(count);
    for (var i = 0; i < count; i++) {
      pixels[i] = _luma(rgba, i * 4);
    }
    return PreviewLumaFrame._(identity, pixels.asUnmodifiableView());
  }

  static bool _validDimensions(PreviewFrameIdentity identity) =>
      identity.width > 0 && identity.width <= SelectedVideoFrame.maxDimension &&
      identity.height > 0 && identity.height <= SelectedVideoFrame.maxDimension;

  static int _luma(ByteData rgba, int offset) {
    if (rgba.getUint8(offset + 3) != 255) {
      throw const FormatException('Expected opaque preview pixels.');
    }
    final r = rgba.getUint8(offset);
    final g = rgba.getUint8(offset + 1);
    final b = rgba.getUint8(offset + 2);
    return (77 * r + 150 * g + 29 * b) >> 8;
  }

  int at(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) {
      throw RangeError('Pixel outside preview.');
    }
    return _values[y * width + x];
  }
}
