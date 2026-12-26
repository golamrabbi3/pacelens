import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// Maps the visible region of a contain-fit image, including bounded zoom/pan.
class FrameViewportTransform {
  FrameViewportTransform({
    required this.imageSize,
    required this.viewportSize,
    this.zoom = 1,
    this.pan = Offset.zero,
  }) : imageRect = _zoomRect(imageSize, viewportSize, zoom, pan);

  static const double maxZoom = 4;
  final Size imageSize;
  final Size viewportSize;
  final double zoom;

  /// Fraction of available translation in each axis, from -1 to +1.
  final Offset pan;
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

  static Rect _zoomRect(Size image, Size viewport, double zoom, Offset pan) {
    if (!zoom.isFinite || zoom < 1 || zoom > maxZoom ||
        !pan.isFinite || pan.dx.abs() > 1 || pan.dy.abs() > 1) {
      throw ArgumentError('Invalid preview zoom or pan.');
    }
    final fit = _fit(image, viewport);
    if (fit.isEmpty) return Rect.zero;
    final scaled = Rect.fromCenter(
      center: fit.center,
      width: fit.width * zoom,
      height: fit.height * zoom,
    );
    final range = _panRange(scaled.size, viewport);
    return scaled.shift(Offset(pan.dx * range.dx, pan.dy * range.dy));
  }

  static Offset _panRange(Size scaled, Size viewport) => Offset(
    math.max(0.0, (scaled.width - viewport.width) / 2),
    math.max(0.0, (scaled.height - viewport.height) / 2),
  );

  Offset panAfter(Offset delta, {Offset? from}) {
    final range = _panRange(imageRect.size, viewportSize);
    final current = from ?? pan;
    return Offset(
      _shiftAxis(current.dx, delta.dx, range.dx),
      _shiftAxis(current.dy, delta.dy, range.dy),
    );
  }

  static double _shiftAxis(double current, double delta, double range) =>
      range <= 0 ? 0 : (current + delta / range).clamp(-1.0, 1.0).toDouble();

  Offset? toImage(Offset point) {
    if (!(Offset.zero & viewportSize).contains(point) ||
        !imageRect.contains(point)) return null;
    return Offset(
      (point.dx - imageRect.left) / imageRect.width * imageSize.width,
      (point.dy - imageRect.top) / imageRect.height * imageSize.height,
    );
  }

  /// Maps a raster-edge rectangle using the same transform as annotations.
  Rect toViewportRect(Rect rect) =>
      Rect.fromPoints(toViewport(rect.topLeft), toViewport(rect.bottomRight));

  Offset toViewport(Offset point) => Offset(
    imageRect.left + point.dx / imageSize.width * imageRect.width,
    imageRect.top + point.dy / imageSize.height * imageRect.height,
  );
}
