import 'package:flutter/material.dart';

import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import 'frame_seek_controls.dart';

/// Select human-reviewed boundaries on the currently displayed exact preview.
class MeasurementWindowControls extends StatelessWidget {
  const MeasurementWindowControls({
    super.key,
    required this.track,
    required this.currentFrame,
    required this.isBusy,
    required this.onSelect,
    required this.onClear,
  });

  final PreviewTrack track;
  final PreviewFrameIdentity? currentFrame;
  final bool isBusy;
  final ValueChanged<MeasurementBoundary> onSelect;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Measurement window', style: Theme.of(context).textTheme.titleMedium),
      const Text(
        'Save an accepted point on each boundary. Start must precede end. '
        'No release, impact or speed is inferred.',
      ),
      _summary(),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          _boundaryButton('Set start', MeasurementBoundary.start),
          _boundaryButton('Set end', MeasurementBoundary.end),
          TextButton(
            onPressed: isBusy || track.window.isEmpty ? null : onClear,
            child: const Text('Clear window'),
          ),
        ],
      ),
    ],
  );

  Widget _summary() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Start: ${_label(track.window.start)}'),
      Text('End: ${_label(track.window.end)}'),
      if (track.window.isComplete)
        Text('Video-time span: ${previewTimeLabel(track.window.elapsed!)} ms · '
            '${track.windowAcceptedPoints.length} accepted points'),
    ],
  );

  String _label(PreviewFrameIdentity? frame) =>
      frame == null ? 'Not selected' : '${previewTimeLabel(frame.timestamp)} ms';

  Widget _boundaryButton(String label, MeasurementBoundary boundary) {
    final frame = currentFrame;
    final enabled = !isBusy &&
        frame != null &&
        track.canSelectBoundary(frame, boundary);
    return OutlinedButton(
      onPressed: enabled ? () => onSelect(boundary) : null,
      child: Text(label),
    );
  }
}
