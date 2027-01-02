import 'package:flutter/material.dart';

import '../../domain/services/preview_motion_candidates.dart';

/// Review-only regions; selection places a draft, never a saved point.
class MotionCandidatePanel extends StatelessWidget {
  const MotionCandidatePanel({
    super.key, required this.result, required this.onChoose, this.selected,
  });

  final PreviewMotionResult result;
  final PreviewMotionRegion? selected;
  final ValueChanged<PreviewMotionRegion> onChoose;

  String get _message => switch (result.status) {
    PreviewMotionStatus.candidates => 'Choose a numbered region to inspect and correct its centre. '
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
              _regionChip(i),
          ],
        ),
    ],
  );

  Widget _regionChip(int index) {
    final region = result.regions[index];
    final active = identical(region, selected);
    return Semantics(
      selected: active,
      child: ActionChip(
        avatar: active ? const Icon(Icons.check, size: 18) : null,
        label: Text('Region ${index + 1} · ${region.changedPixels} px'),
        onPressed: () => onChoose(region),
      ),
    );
  }
}
