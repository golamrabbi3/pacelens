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

  test('zoom and pan preserve coordinates and reject off-viewport taps', () {
    final transform = FrameViewportTransform(
      imageSize: const Size(120, 80),
      viewportSize: const Size(400, 400),
      zoom: 2,
      pan: const Offset(1, -1),
    );
    expect(transform.imageRect.left, 0);
    expect(transform.imageRect.bottom, closeTo(400, 0.00001));
    const point = Offset(30, 40);
    final mapped = transform.toImage(transform.toViewport(point))!;
    expect(mapped.dx, closeTo(point.dx, 0.00001));
    expect(mapped.dy, closeTo(point.dy, 0.00001));
    expect(transform.toImage(const Offset(401, 200)), isNull);
  });

  test('pan translation clamps and does not pan a letterboxed axis', () {
    final transform = FrameViewportTransform(
      imageSize: const Size(100, 400),
      viewportSize: const Size(400, 400),
      zoom: 2,
    );
    expect(transform.panAfter(const Offset(2000, -2000)), const Offset(0, -1));
    expect(transform.toImage(const Offset(5, 200)), isNull);
    expect(transform.panAfter(const Offset(0, 50), from: const Offset(0, 0.5)),
        const Offset(0, 0.75));
  });

  test('invalid magnification and pan are rejected', () {
    for (final zoom in [double.nan, 0.5, 5.0]) {
      expect(() => FrameViewportTransform(
        imageSize: const Size(120, 80),
        viewportSize: const Size(400, 400),
        zoom: zoom,
      ), throwsArgumentError);
    }
    expect(() => FrameViewportTransform(
      imageSize: const Size(120, 80),
      viewportSize: const Size(400, 400),
      pan: const Offset(2, 0),
    ), throwsArgumentError);
  });
}
