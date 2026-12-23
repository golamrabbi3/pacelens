import 'package:flutter/painting.dart';

/// Coordinate mapping for a centered BoxFit.contain frame. Letterbox taps
/// are not image observations.
class FrameViewportTransform {
  FrameViewportTransform({required this.imageSize, required Size viewportSize})
    : imageRect = _fit(imageSize, viewportSize);

  final Size imageSize;
  final Rect imageRect;

  static Rect _fit(Size image, Size viewport) {
    if (!_validSize(image) || !_validSize(viewport)) return Rect.zero;
    final destination = applyBoxFit(BoxFit.contain, image, viewport).destination;
    return Alignment.center.inscribe(destination, Offset.zero & viewport);
  }

  static bool _validSize(Size size) =>
      size.width.isFinite &&
      size.height.isFinite &&
      size.width > 0 &&
      size.height > 0;

  Offset? toImage(Offset point) {
    if (!imageRect.contains(point)) return null;
    return Offset(
      (point.dx - imageRect.left) / imageRect.width * imageSize.width,
      (point.dy - imageRect.top) / imageRect.height * imageSize.height,
    );
  }

  Offset toViewport(Offset point) => Offset(
    imageRect.left + point.dx / imageSize.width * imageRect.width,
    imageRect.top + point.dy / imageSize.height * imageRect.height,
  );
}
