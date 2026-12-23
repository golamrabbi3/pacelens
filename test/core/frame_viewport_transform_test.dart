import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/math/frame_viewport_transform.dart';

void main() {
  test('letterboxing maps taps in the image and rejects bars', () {
    final transform = FrameViewportTransform(
      imageSize: const Size(120, 80),
      viewportSize: const Size(400, 400),
    );
    expect(transform.imageRect.center, const Offset(200, 200));
    expect(transform.toImage(const Offset(200, 30)), isNull);
    final centre = transform.toImage(const Offset(200, 200))!;
    expect(centre.dx, closeTo(60, 0.00001));
    expect(centre.dy, closeTo(40, 0.00001));
    expect(transform.toViewport(const Offset(60, 40)), const Offset(200, 200));
  });

  test('portrait preview rejects side bars and preserves point coordinates', () {
    final transform = FrameViewportTransform(
      imageSize: const Size(160, 320),
      viewportSize: const Size(400, 320),
    );
    expect(transform.imageRect, const Rect.fromLTWH(120, 0, 160, 320));
    expect(transform.toImage(const Offset(119, 100)), isNull);
    const point = Offset(33, 111);
    expect(transform.toImage(transform.toViewport(point)), point);
  });

  test('zero-sized view rejects taps', () {
    final transform = FrameViewportTransform(
      imageSize: const Size(120, 80),
      viewportSize: Size.zero,
    );
    expect(transform.toImage(Offset.zero), isNull);
  });
}
