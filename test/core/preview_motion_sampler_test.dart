import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/services/open_cv_motion_tracker.dart';
import 'package:pacelens/domain/services/preview_motion_sampler.dart';

PreviewMotionSampler _plane(Uint8List bytes, {
  int width = 6, int height = 6, int rowStride = 12, int pixelStride = 2,
  MotionPlaneEncoding encoding = MotionPlaneEncoding.luma,
}) => PreviewMotionSampler(
  width: width, height: height, rowStride: rowStride, pixelStride: pixelStride,
  encoding: encoding, bytes: bytes,
);

void main() {
  test('honors active luma row and pixel strides without reading padding', () {
    final bytes = Uint8List(72)..fillRange(0, 72, 255);
    bytes[0] = 10;
    bytes[6] = 20;
    bytes[36] = 30;
    bytes[42] = 40;
    expect(_plane(bytes).sample()!.values, [10, 20, 30, 40]);
  });

  test('rejects truncated active raster even if sampled offsets exist', () {
    expect(_plane(Uint8List(70)).sample(), isNull);
    expect(_plane(Uint8List(71)).sample(), isNotNull);
    expect(_plane(Uint8List(72), rowStride: 10).sample(), isNull);
    expect(_plane(Uint8List(72), pixelStride: 0).sample(), isNull);
  });

  test('converts BGRA with padded rows and ignores alpha', () {
    final bytes = Uint8List(27 * 6);
    bytes.setRange(0, 4, [255, 0, 0, 255]);
    bytes.setRange(12, 16, [0, 255, 0, 0]);
    bytes.setRange(81, 85, [0, 0, 255, 255]);
    final plane = _plane(bytes, rowStride: 27, pixelStride: 4,
      encoding: MotionPlaneEncoding.bgra);
    expect(plane.sample()!.values, [29, 150, 76, 0]);
  });

  test('rejects inconsistent BGRA stride and unsupported raster', () {
    expect(_plane(Uint8List(200), rowStride: 30, pixelStride: 5,
      encoding: MotionPlaneEncoding.bgra).sample(), isNull);
    expect(_plane(Uint8List(72), width: 0).sample(), isNull);
    expect(_plane(Uint8List(72), width: 2).sample(), isNull);
  });

  test('bounds unusually tall grids and keeps encoding in frame identity', () {
    final frame = _plane(Uint8List(30 * 4000), width: 30, height: 4000,
      rowStride: 30, pixelStride: 1).sample()!;
    expect(frame.gridHeight, lessThanOrEqualTo(320));
    expect(frame.values.length, frame.gridWidth * frame.gridHeight);
    final luma = _plane(Uint8List(72)).sample()!;
    final bgra = _plane(Uint8List(144), rowStride: 24, pixelStride: 4,
      encoding: MotionPlaneEncoding.bgra).sample()!;
    expect(luma.matches(bgra), isFalse);
  });
}
