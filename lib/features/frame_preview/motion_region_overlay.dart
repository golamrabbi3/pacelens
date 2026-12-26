import 'package:flutter/material.dart';

import '../../core/math/frame_viewport_transform.dart';
import '../../domain/services/preview_motion_candidates.dart';

/// Display only: draws changed regions from the exact displayed preview.
class MotionRegionOverlay extends CustomPainter {
  const MotionRegionOverlay({
    required this.transform,
    required this.result,
    this.selected,
  });

  final FrameViewportTransform transform;
  final PreviewMotionResult result;
  final PreviewMotionRegion? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final clip = transform.imageRect.intersect(Offset.zero & size);
    if (clip.isEmpty || result.status != PreviewMotionStatus.candidates) return;
    canvas.save();
    try {
      canvas.clipRect(clip);
      for (var i = 0; i < result.regions.length; i++) {
        _drawRegion(canvas, clip, result.regions[i], i + 1);
      }
    } finally {
      canvas.restore();
    }
  }

  void _drawRegion(Canvas canvas, Rect clip, PreviewMotionRegion region, int number) {
    final bounds = transform.toViewportRect(region.bounds);
    final visible = bounds.intersect(clip);
    if (visible.isEmpty) return;
    final color = identical(region, selected) ? Colors.amberAccent : Colors.cyanAccent;
    _outline(canvas, bounds, color);
    _label(canvas, clip, visible, number, color);
  }

  void _outline(Canvas canvas, Rect bounds, Color color) {
    final stroke = Paint()..style = PaintingStyle.stroke;
    stroke.color = Colors.black;
    stroke.strokeWidth = 3;
    canvas.drawRect(bounds, stroke);
    stroke.color = color;
    stroke.strokeWidth = 1.5;
    canvas.drawRect(bounds, stroke);
  }

  void _label(Canvas canvas, Rect clip, Rect visible, int number, Color color) {
    final text = TextPainter(
      text: TextSpan(text: '$number', style: TextStyle(color: color, fontSize: 12)),
      textDirection: TextDirection.ltr,
    )..layout();
    try {
      final origin = _labelOrigin(clip, visible, text.size);
      canvas.drawRect((origin & text.size).inflate(2), Paint()..color = Colors.black);
      text.paint(canvas, origin);
    } finally {
      text.dispose();
    }
  }

  Offset _labelOrigin(Rect clip, Rect visible, Size label) {
    final right = clip.right - label.width - 2;
    final x = visible.left.clamp(clip.left + 2, right < clip.left + 2 ? clip.left + 2 : right);
    final above = visible.top - label.height - 2;
    return Offset(x.toDouble(), above < clip.top + 2 ? clip.top + 2 : above);
  }

  @override
  bool shouldRepaint(covariant MotionRegionOverlay oldDelegate) =>
      oldDelegate.transform.imageRect != transform.imageRect ||
      oldDelegate.transform.imageSize != transform.imageSize ||
      !identical(oldDelegate.result, result) ||
      !identical(oldDelegate.selected, selected);
}
