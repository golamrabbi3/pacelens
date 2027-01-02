import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/entities/manual_preview_point.dart';
import 'zoomable_frame_preview.dart';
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
      const Text('Reviewed-sample replay'),
      const Text('Review only: 500 ms pause between loaded samples. '
          'Not original playback speed; no intermediate frames are inferred.'),
      const SizedBox(height: 12),
      Text('Review sample ${replay.index + 1} of ${replay.entries.length}'),
      Text('Saved time: ${previewTimeLabel(replay.current.timestamp)} ms'),
      if (!replay.current.isAccepted)
        Text(_reviewNotice),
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

  Widget _frame() => ZoomableFramePreview(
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
        child: const Text('Previous sample'),
      ),
      OutlinedButton(
        onPressed: _manual && !replay.atEnd
            ? () => unawaited(replay.seek(replay.index + 1))
            : null,
        child: const Text('Next sample'),
      ),
      if (_manual && !replay.hasExactPreview)
        OutlinedButton(
          onPressed: () => unawaited(replay.seek(replay.index)),
          child: const Text('Retry saved sample'),
        ),
      FilledButton(
        onPressed: replay.isPlaying
            ? replay.pause
            : replay.canPlay ? replay.play : null,
        child: Text(replay.isPlaying ? 'Pause review' : 'Play review'),
      ),
    ],
  );

  String get _reviewNotice => switch (replay.current.status) {
    null => 'Unresolved sample — no confirmed point. Continue manually or return to editing.',
    PreviewPointStatus.uncertain => 'Uncertain sample — no accepted marker. Continue manually or return to editing.',
    PreviewPointStatus.rejected => 'Rejected sample — no accepted marker. Continue manually or return to editing.',
    PreviewPointStatus.accepted => '',
  };

  bool get _manual => !replay.frames.isBusy && !replay.isPlaying;
}
