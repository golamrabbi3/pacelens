import 'package:flutter/material.dart';

import '../../domain/services/preview_motion_candidates.dart';

/// Review-only regions; selection places a draft, never a saved point.
class MotionCandidatePanel extends StatelessWidget {
  const MotionCandidatePanel({super.key, required this.result, required this.onChoose});

  final PreviewMotionResult result;
  final ValueChanged<PreviewMotionRegion> onChoose;

  String get _message => switch (result.status) {
    PreviewMotionStatus.candidates => 'Choose a region to inspect and correct its centre. '
        'Motion does not identify an object or establish confidence.',
    PreviewMotionStatus.noMotion => 'No distinct motion regions found. Place a point manually.',
    PreviewMotionStatus.sceneChange => 'Large scene change detected. Place a point manually.',
    PreviewMotionStatus.incompatible => 'Sample timing or raster is incompatible. Place a point manually.',
    PreviewMotionStatus.tooManyCandidates => 'Too many motion regions. Place a point manually.',
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(_message),
      if (result.status == PreviewMotionStatus.candidates)
        Wrap(
          spacing: 8,
          children: [
            for (var i = 0; i < result.regions.length; i++)
              ActionChip(
                label: Text('Region ${i + 1} · ${result.regions[i].changedPixels} px'),
                onPressed: () => onChoose(result.regions[i]),
              ),
          ],
        ),
    ],
  );
}
