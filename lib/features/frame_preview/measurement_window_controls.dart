import 'package:flutter/material.dart';

import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/entities/preview_window_diagnostics.dart';
import '../../domain/entities/video_timestamp_index.dart';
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
    this.timestampIndex,
  });

  final PreviewTrack track;
  final PreviewFrameIdentity? currentFrame;
  final bool isBusy;
  final ValueChanged<MeasurementBoundary> onSelect;
  final VoidCallback onClear;
  final VideoTimestampIndex? timestampIndex;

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
      if (track.window.isComplete) _diagnostics(),
    ],
  );

  Widget _diagnostics() {
    final diagnostic = PreviewWindowDiagnostics.inspect(track, index: timestampIndex)!;
    return _WindowDiagnosticsView(diagnostic);
  }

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

class _WindowDiagnosticsView extends StatelessWidget {
  const _WindowDiagnosticsView(this.diagnostics);

  final PreviewWindowDiagnostics diagnostics;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Video-time span: ${previewTimeLabel(diagnostics.span)} ms · '
          '${diagnostics.acceptedCount} accepted points'),
      Text('${diagnostics.uncertainCount} uncertain · '
          '${diagnostics.rejectedCount} rejected'),
      if (diagnostics.unresolvedCount > 0)
        Text('Unresolved samples: ${diagnostics.unresolvedCount} (measurement blocked)'),
      Text('Longest accepted-point gap: '
          '${previewTimeLabel(diagnostics.longestAcceptedGap)} ms'),
      if (diagnostics.coverage != null)
        _coverage(diagnostics.coverage!)
      else
        const Text('Load sample timestamps to compare candidate coverage.'),
    ],
  );

  Widget _coverage(PreviewCandidateCoverage coverage) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Candidate times with accepted points: '
          '${coverage.matchedAccepted} of ${coverage.candidates}'),
      Text('Accepted points with matching native time values: '
          '${coverage.nativeMatchedAccepted} of ${diagnostics.acceptedCount}'),
      Text('Unannotated candidate times: ${coverage.unannotated} · '
          'uncertain/rejected: ${coverage.matchedNonAccepted}'),
      if (coverage.conflictingCandidates > 0)
        Text('Candidate times with conflicting native values: ${coverage.conflictingCandidates}'),
      if (coverage.matchedUnresolved > 0)
        Text('Candidate times explicitly unresolved: ${coverage.matchedUnresolved}'),
      if (coverage.unresolvedOutsideIndex > 0)
        Text('Unresolved times absent or different in index: ${coverage.unresolvedOutsideIndex}'),
      if (coverage.acceptedOutsideIndex > 0)
        Text('Accepted times absent or different in index: ${coverage.acceptedOutsideIndex}'),
      const Text('Candidate matches are not verified decoded-frame coverage.'),
    ],
  );
}
