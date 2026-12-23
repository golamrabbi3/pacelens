import 'package:flutter/material.dart';

import '../../core/math/frame_viewport_transform.dart';
import 'decoded_frame_preview.dart';

/// RawImage uses a render-owned clone; the preview session owns its image
/// handle. No ImageProvider cache accumulates previously visited PNGs.
class FramePreviewViewport extends StatelessWidget {
  const FramePreviewViewport({
    super.key,
    required this.preview,
    this.pointA,
    this.pointB,
    this.objectPoint,
    this.objectColor = Colors.lightGreenAccent,
    this.onPoint,
  });

  final DecodedFramePreview preview;
  final Offset? pointA;
  final Offset? pointB;
  final Offset? objectPoint;
  final Color objectColor;
  final ValueChanged<Offset>? onPoint;

  Size get _imageSize =>
      Size(preview.frame.width.toDouble(), preview.frame.height.toDouble());

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 320,
    child: LayoutBuilder(
      builder: (context, constraints) => _surface(constraints.biggest),
    ),
  );

  Widget _surface(Size viewportSize) {
    final transform = FrameViewportTransform(
      imageSize: _imageSize,
      viewportSize: viewportSize,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: onPoint == null
          ? null
          : (event) {
              final point = transform.toImage(event.localPosition);
              if (point != null) onPoint?.call(point);
            },
      child: _layers(transform),
    );
  }

  Widget _layers(FrameViewportTransform transform) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Colors.black),
      RawImage(image: preview.image, fit: BoxFit.contain),
      IgnorePointer(
        child: CustomPaint(
          painter: _FrameOverlay(transform, pointA, pointB, objectPoint, objectColor),
        ),
      ),
    ],
  );
}

class _FrameOverlay extends CustomPainter {
  const _FrameOverlay(this.transform, this.pointA, this.pointB, this.objectPoint, this.objectColor);

  final FrameViewportTransform transform;
  final Offset? pointA;
  final Offset? pointB;
  final Offset? objectPoint;
  final Color objectColor;

  @override
  void paint(Canvas canvas, Size size) {
    _drawCalibration(canvas);
    final point = objectPoint;
    if (point != null) _marker(canvas, transform.toViewport(point), objectColor);
  }

  void _drawCalibration(Canvas canvas) {
    final a = pointA == null ? null : transform.toViewport(pointA!);
    final b = pointB == null ? null : transform.toViewport(pointB!);
    final line = Paint()
      ..color = Colors.cyanAccent
      ..strokeWidth = 2;
    if (a != null && b != null) canvas.drawLine(a, b, line);
    if (a != null) _marker(canvas, a, Colors.cyanAccent);
    if (b != null) _marker(canvas, b, Colors.amberAccent);
  }

  void _marker(Canvas canvas, Offset point, Color color) {
    canvas.drawCircle(point, 8, Paint()..color = Colors.black);
    canvas.drawCircle(point, 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _FrameOverlay oldDelegate) =>
      oldDelegate.transform.imageRect != transform.imageRect ||
      oldDelegate.transform.imageSize != transform.imageSize ||
      oldDelegate.pointA != pointA ||
      oldDelegate.pointB != pointB ||
      oldDelegate.objectPoint != objectPoint ||
      oldDelegate.objectColor != objectColor;
}
