import 'package:flutter/material.dart';

import '../../domain/services/preview_scene_comparison.dart';
import 'frame_seek_controls.dart';

class PreviewScenePanel extends StatelessWidget {
  const PreviewScenePanel({super.key, required this.report});

  final PreviewSceneReport report;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Scene appearance check', style: Theme.of(context).textTheme.titleMedium),
      Text(_summary()),
      if (report.worstTime != null)
        Text('Largest changed-patch count at ${previewTimeLabel(report.worstTime!)} ms.'),
      if (report.offsets != null) _offsetSummary(),
      const Text('Appearance and bounded translation only. Foreground motion or lighting can affect this check; it cannot establish camera stability.'),
    ],
  );

  Widget _offsetSummary() {
    final offsets = report.offsets!;
    final shift = offsets.largestShift;
    return Text(shift == null
        ? 'No coherent integer offset in the bounded patch search.'
        : 'Coherent offsets in ${offsets.coherentFrames} of ${report.comparedFrames} previews. '
          'Largest: (${shift.$1}, ${shift.$2}) preview px at ${previewTimeLabel(offsets.time!)} ms.');
  }

  String _summary() => switch (report.status) {
    PreviewSceneStatus.unavailable => 'Scene comparison unavailable.',
    PreviewSceneStatus.insufficientTexture => 'Insufficient distributed reference texture for scene comparison.',
    PreviewSceneStatus.compared => 'Up to ${report.maximumChangedPatches} of ${report.referencePatchCount} reference patches changed across ${report.comparedFrames} compared previews.',
  };
}
