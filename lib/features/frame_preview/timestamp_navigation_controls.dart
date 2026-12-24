import 'package:flutter/material.dart';

import '../../domain/entities/video_timestamp_index.dart';
import 'frame_seek_controls.dart';

/// Opt-in compressed-sample navigation. The session validates decoded time.
class TimestampNavigationControls extends StatelessWidget {
  const TimestampNavigationControls({
    super.key,
    required this.index,
    required this.anchor,
    required this.hasPreview,
    required this.isBusy,
    required this.error,
    required this.onLoad,
    required this.onSeek,
  });

  final VideoTimestampIndex? index;
  final Duration anchor;
  final bool hasPreview;
  final bool isBusy;
  final String? error;
  final VoidCallback onLoad;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final loaded = index;
    return loaded == null ? _loadControls() : _navigation(loaded);
  }

  Widget _loadControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton(
        onPressed: isBusy ? null : onLoad,
        child: Text(
          error == null ? 'Load sample timestamps' : 'Retry sample timestamps',
        ),
      ),
      if (error != null) Text(error!),
    ],
  );

  Widget _navigation(VideoTimestampIndex loaded) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${loaded.timestamps.length} sample candidates · exact preview required',
      ),
      Text(
        '${hasPreview ? 'Decoded time' : 'Requested time'}: '
        '${previewTimeLabel(anchor)} ms',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          _candidateButton('Previous sample', loaded.previousBefore(anchor)),
          _candidateButton('Next sample', loaded.nextAfter(anchor)),
          if (!hasPreview && loaded.contains(anchor))
            _candidateButton('Retry exact sample', anchor),
        ],
      ),
    ],
  );

  Widget _candidateButton(String label, Duration? timestamp) => OutlinedButton(
    onPressed: isBusy || timestamp == null ? null : () => onSeek(timestamp),
    child: Text(label),
  );
}
