import 'package:flutter/material.dart';

import '../../domain/entities/manual_preview_point.dart';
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
