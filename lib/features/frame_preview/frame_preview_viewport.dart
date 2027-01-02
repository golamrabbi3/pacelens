import 'package:flutter/material.dart';

import '../../core/math/frame_viewport_transform.dart';
import '../../domain/services/preview_motion_candidates.dart';
import 'decoded_frame_preview.dart';
import 'motion_region_overlay.dart';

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
    this.motionResult,
    this.selectedMotionRegion,
    this.onPoint,
    this.zoom = 1,
    this.pan = Offset.zero,
    this.onPan,
  });

  final DecodedFramePreview preview;
  final Offset? pointA;
  final Offset? pointB;
  final Offset? objectPoint;
  final Color objectColor;
  final PreviewMotionResult? motionResult;
  final PreviewMotionRegion? selectedMotionRegion;
  final ValueChanged<Offset>? onPoint;
  final double zoom;
  final Offset pan;
  final void Function(FrameViewportTransform, Offset)? onPan;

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
      zoom: zoom,
      pan: pan,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: onPoint == null ? null : (event) => _tap(transform, event),
      onPanUpdate: zoom == 1 || onPan == null
          ? null
          : (event) => onPan?.call(transform, event.delta),
      child: _layers(transform),
    );
  }

  void _tap(FrameViewportTransform transform, TapUpDetails event) {
    final point = transform.toImage(event.localPosition);
    if (point != null) onPoint?.call(point);
  }

  Widget _layers(FrameViewportTransform transform) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        Positioned.fromRect(
          rect: transform.imageRect,
          child: RawImage(
            image: preview.image,
            fit: BoxFit.fill,
            filterQuality: zoom == 1 ? FilterQuality.low : FilterQuality.none,
          ),
        ),
        if (motionResult?.frame == preview.frame.identity)
          IgnorePointer(child: CustomPaint(painter: MotionRegionOverlay(
            transform: transform, result: motionResult!, selected: selectedMotionRegion,
          ))),
        IgnorePointer(
          child: CustomPaint(
            painter: _FrameOverlay(
              transform, pointA, pointB, objectPoint, objectColor,
            ),
          ),
        ),
      ],
    ),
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
