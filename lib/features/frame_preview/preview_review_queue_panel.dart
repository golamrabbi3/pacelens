import 'package:flutter/material.dart';

import '../../domain/entities/preview_review_queue.dart';
import 'frame_seek_controls.dart';

class PreviewReviewQueuePanel extends StatelessWidget {
  const PreviewReviewQueuePanel({
    super.key, required this.queue, required this.isBusy, required this.onOpen,
  });

  final PreviewReviewQueue queue;
  final bool isBusy;
  final ValueChanged<Duration> onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Unreviewed sample queue'),
      const Text('Open an exact sample, then save a confirmed point or mark it unresolved. Candidate times are not decoded images.'),
      if (queue.candidates.isEmpty)
        const Text('No remaining unannotated indexed samples in this window.'),
      Wrap(
        spacing: 8,
        children: queue.candidates.map(_candidate).toList(),
      ),
      if (queue.hasMore)
        const Text('More samples will appear as this group is reviewed.'),
    ],
  );

  Widget _candidate(Duration time) => OutlinedButton(
    onPressed: isBusy ? null : () => onOpen(time),
    child: Text('${previewTimeLabel(time)} ms'),
  );
}
