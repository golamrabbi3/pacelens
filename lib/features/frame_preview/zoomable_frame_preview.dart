import 'package:flutter/material.dart';

import '../../core/math/frame_viewport_transform.dart';
import '../../domain/services/preview_motion_candidates.dart';
import 'decoded_frame_preview.dart';
import 'frame_preview_viewport.dart';

/// Display-only magnification of the existing raster; points stay in image units.
class ZoomableFramePreview extends StatefulWidget {
  const ZoomableFramePreview({
    super.key,
    required this.preview,
    this.pointA,
    this.pointB,
    this.objectPoint,
    this.objectColor = Colors.lightGreenAccent,
    this.motionResult,
    this.selectedMotionRegion,
    this.onPoint,
  });

  final DecodedFramePreview preview;
  final Offset? pointA;
  final Offset? pointB;
  final Offset? objectPoint;
  final Color objectColor;
  final PreviewMotionResult? motionResult;
  final PreviewMotionRegion? selectedMotionRegion;
  final ValueChanged<Offset>? onPoint;

  @override
  State<ZoomableFramePreview> createState() => _ZoomableFramePreviewState();
}

class _ZoomableFramePreviewState extends State<ZoomableFramePreview> {
  double _zoom = 1;
  Offset _pan = Offset.zero;

  @override
  void didUpdateWidget(covariant ZoomableFramePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.preview, widget.preview)) return;
    _resetView();
  }

  void _resetView() {
    _zoom = 1;
    _pan = Offset.zero;
  }

  void _setZoom(double value) {
    setState(() {
      _zoom = value;
      if (value == 1) _pan = Offset.zero;
    });
  }

  void _setPan(FrameViewportTransform transform, Offset delta) =>
      setState(() => _pan = transform.panAfter(delta, from: _pan));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [_viewport(), _controls()],
  );

  Widget _viewport() => FramePreviewViewport(
    preview: widget.preview,
    pointA: widget.pointA,
    pointB: widget.pointB,
    objectPoint: widget.objectPoint,
    objectColor: widget.objectColor,
    motionResult: widget.motionResult,
    selectedMotionRegion: widget.selectedMotionRegion,
    onPoint: widget.onPoint,
    zoom: _zoom,
    pan: _pan,
    onPan: _setPan,
  );

  Widget _controls() => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      IconButton(
        tooltip: 'Zoom out',
        onPressed: _zoom > 1 ? () => _setZoom(_zoom / 2) : null,
        icon: const Icon(Icons.zoom_out),
      ),
      Text('${_zoom.toStringAsFixed(0)}×'),
      IconButton(
        tooltip: 'Zoom in',
        onPressed: _zoom < FrameViewportTransform.maxZoom
            ? () => _setZoom(_zoom * 2)
            : null,
        icon: const Icon(Icons.zoom_in),
      ),
      TextButton(
        onPressed: _zoom == 1 ? null : () => setState(_resetView),
        child: const Text('Fit frame'),
      ),
      if (_zoom > 1) Text(widget.onPoint == null
          ? 'Drag to pan.'
          : 'Drag to pan. Tap to place.'),
    ],
  );
}
