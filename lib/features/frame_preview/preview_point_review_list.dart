import 'package:flutter/material.dart';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import 'frame_seek_controls.dart';

class PreviewPointReviewList extends StatelessWidget {
  const PreviewPointReviewList({
    super.key,
    required this.points,
    required this.isBusy,
    required this.onReview,
    required this.onDelete,
  });

  final List<ManualPreviewPoint> points;
  final bool isBusy;
  final ValueChanged<ManualPreviewPoint> onReview;
  final ValueChanged<ManualPreviewPoint> onDelete;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Review saved points (${points.length})'),
        SizedBox(
          height: 220,
          child: ListView.builder(
            primary: false,
            itemCount: points.length,
            itemBuilder: (context, index) => _pointTile(points[index]),
          ),
        ),
      ],
    );
  }

  Widget _pointTile(ManualPreviewPoint point) => ListTile(
    title: Text('${previewTimeLabel(point.timestamp)} ms'),
    subtitle: Text('${point.status.name} • tap to review'),
    trailing: IconButton(
      icon: const Icon(Icons.delete_outline),
      tooltip: 'Delete saved point',
      onPressed: isBusy ? null : () => onDelete(point),
    ),
    enabled: !isBusy,
    onTap: isBusy ? null : () => onReview(point),
  );
}

class PreviewGapReviewList extends StatelessWidget {
  const PreviewGapReviewList({
    super.key, required this.gaps, required this.isBusy, required this.onReview,
  });

  final List<PreviewTrackGap> gaps;
  final bool isBusy;
  final ValueChanged<PreviewFrameIdentity> onReview;

  @override
  Widget build(BuildContext context) => gaps.isEmpty ? const SizedBox.shrink() : Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Unresolved samples (${gaps.length})'),
      SizedBox(
        height: 180,
        child: ListView.builder(
          primary: false,
          itemCount: gaps.length,
          itemBuilder: (context, index) => _tile(gaps[index]),
        ),
      ),
    ],
  );

  Widget _tile(PreviewTrackGap gap) => ListTile(
    title: Text('${previewTimeLabel(gap.timestamp)} ms'),
    subtitle: const Text('No confirmed point • tap to review'),
    enabled: !isBusy,
    onTap: isBusy ? null : () => onReview(gap.frameIdentity),
  );
}
