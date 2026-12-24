import 'dart:async';

import 'package:flutter/material.dart';

import 'frame_preview_viewport.dart';
import 'frame_seek_controls.dart';
import 'preview_replay_controller.dart';

class MeasurementReplayPanel extends StatelessWidget {
  const MeasurementReplayPanel({
    super.key,
    required this.replay,
    required this.onClose,
  });

  final PreviewReplayController replay;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([replay, replay.frames]),
    builder: (context, _) => _content(),
  );

  Widget _content() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text('Accepted-point replay'),
      const Text('Review only: 500 ms pause between loaded samples. '
          'Not original playback speed; no intermediate frames are inferred.'),
      const SizedBox(height: 12),
      Text('Saved point ${replay.index + 1} of ${replay.points.length}'),
      Text('Saved time: ${previewTimeLabel(replay.current.timestamp)} ms'),
      if (!replay.isCurrent())
        const Text('Measurement window changed. Return to editing.')
      else ...[
        if (replay.frames.isBusy) const LinearProgressIndicator(),
        if (replay.frames.error != null) Text(replay.frames.error!),
        if (replay.hasExactPreview) _frame(),
        _controls(),
      ],
      TextButton(
        onPressed: replay.frames.isBusy ? null : onClose,
        child: const Text('Back to editing'),
      ),
    ],
  );

  Widget _frame() => FramePreviewViewport(
    preview: replay.frames.preview!,
    objectPoint: replay.current.imagePoint,
  );

  Widget _controls() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      OutlinedButton(
        onPressed: _manual && replay.index > 0
            ? () => unawaited(replay.seek(replay.index - 1))
            : null,
        child: const Text('Previous point'),
      ),
      OutlinedButton(
        onPressed: _manual && !replay.atEnd
            ? () => unawaited(replay.seek(replay.index + 1))
            : null,
        child: const Text('Next point'),
      ),
      if (_manual && !replay.hasExactPreview)
        OutlinedButton(
          onPressed: () => unawaited(replay.seek(replay.index)),
          child: const Text('Retry saved point'),
        ),
      FilledButton(
        onPressed: replay.isPlaying
            ? replay.pause
            : replay.frames.isBusy ? null : replay.play,
        child: Text(replay.isPlaying ? 'Pause review' : 'Play review'),
      ),
    ],
  );

  bool get _manual => !replay.frames.isBusy && !replay.isPlaying;
}
