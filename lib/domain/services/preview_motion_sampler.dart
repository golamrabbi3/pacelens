import 'dart:math' as math;
import 'dart:typed_data';

import 'live_motion_tracker.dart';

/// Copies a bounded grid from a validated first plane. Unknown/truncated
/// layouts must not turn missing bytes into seemingly observed black pixels.
class PreviewMotionSampler {
  const PreviewMotionSampler({
    required this.width,
    required this.height,
    required this.rowStride,
    required this.pixelStride,
    required this.encoding,
    required this.bytes,
  });

  static const maximumGridSide = MotionFrame.maximumGridSide;
  final int width;
  final int height;
  final int rowStride;
  final int pixelStride;
  final MotionPlaneEncoding encoding;
  final Uint8List bytes;

  int get _pixelBytes => encoding == MotionPlaneEncoding.bgra ? 4 : 1;

  bool get _valid {
    if (width <= 0 || height <= 0 || pixelStride < _pixelBytes) return false;
    if (encoding == MotionPlaneEncoding.bgra && pixelStride != 4) return false;
    if (rowStride < _pixelBytes ||
        width - 1 > (rowStride - _pixelBytes) ~/ pixelStride) return false;
    final activeRowBytes = (width - 1) * pixelStride + _pixelBytes;
    return bytes.length >= activeRowBytes &&
        height - 1 <= (bytes.length - activeRowBytes) ~/ rowStride;
  }

  int get _step {
    final nominal = math.max(3, math.min(width ~/ 160, height ~/ 90));
    final longest = math.max(width, height);
    return math.max(nominal, (longest + maximumGridSide - 1) ~/ maximumGridSide);
  }

  MotionFrame? sample() {
    if (!_valid) return null;
    final step = _step;
    final gridWidth = width ~/ step;
    final gridHeight = height ~/ step;
    if (gridWidth == 0 || gridHeight == 0) return null;
    return MotionFrame(
      width: width, height: height, gridWidth: gridWidth,
      gridHeight: gridHeight, step: step, encoding: encoding,
      values: _sampleGrid(gridWidth, gridHeight, step),
    );
  }

  Uint8List _sampleGrid(int columns, int rows, int step) {
    final values = Uint8List(columns * rows);
    for (var gy = 0; gy < rows; gy++) {
      for (var gx = 0; gx < columns; gx++) {
        final offset = gy * step * rowStride + gx * step * pixelStride;
        values[gy * columns + gx] = _luma(offset);
      }
    }
    return values;
  }

  int _luma(int offset) {
    if (encoding == MotionPlaneEncoding.luma) return bytes[offset];
    final b = bytes[offset];
    final g = bytes[offset + 1];
    final r = bytes[offset + 2];
    return (0.299 * r + 0.587 * g + 0.114 * b).round();
  }
}
