import 'package:flutter/widgets.dart';

/// Keeps guide coordinates in the same fitted widget bounds as the preview.
/// This is not a mapping between native image-stream and display coordinates.
class LiveGuideViewport extends StatelessWidget {
  const LiveGuideViewport({
    super.key,
    required this.aspectRatio,
    required this.preview,
    required this.overlay,
  });

  final double aspectRatio;
  final Widget preview;
  final Widget overlay;

  @override
  Widget build(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: aspectRatio,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [preview, IgnorePointer(child: overlay)],
        ),
      ),
    ),
  );
}
