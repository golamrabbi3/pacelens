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
      if (queue.nativeConflicts.isNotEmpty)
        _conflictNotice(),
      if (queue.candidates.isEmpty)
        Text(queue.nativeConflicts.isEmpty
            ? 'No remaining unannotated indexed samples in this window.'
            : 'No other unannotated indexed samples can be opened.'),
      Wrap(
        spacing: 8,
        children: queue.candidates.map(_candidate).toList(),
      ),
      if (queue.hasMore)
        const Text('More samples will appear as this group is reviewed.'),
    ],
  );

  Widget _conflictNotice() {
    final times = queue.nativeConflicts.take(PreviewReviewQueue.pageSize)
        .map((time) => '${previewTimeLabel(time)} ms').join(', ');
    final more = queue.nativeConflicts.length > PreviewReviewQueue.pageSize ? ' …' : '';
    return Text(
      'Conflicting saved native timestamps (${queue.nativeConflicts.length}): $times$more. '
      'Delete the conflicting saved point before reopening the indexed sample; '
      'reselect window boundaries if needed. '
      'For unresolved markers, open the exact indexed sample to recover the marker; '
      'delete any conflicting saved point first. '
      'A matching rounded key alone is not a reviewed indexed sample.',
    );
  }

  Widget _candidate(Duration time) => OutlinedButton(
    onPressed: isBusy ? null : () => onOpen(time),
    child: Text('${previewTimeLabel(time)} ms'),
  );
}
