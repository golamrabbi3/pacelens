import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/features/frame_preview/preview_point_review_list.dart';

import '../fixtures/preview_fixture.dart';

Widget _reviewList(ManualPreviewPoint point, List<ManualPreviewPoint> reviews, List<ManualPreviewPoint> deletions) =>
    MaterialApp(home: Scaffold(body: PreviewPointReviewList(
      points: [point],
      isBusy: false,
      onReview: reviews.add,
      onDelete: deletions.add,
    )));

void main() {
  testWidgets('review and deletion callbacks retain exact saved identity', (tester) async {
    final point = ManualPreviewPoint.create(
      metadata: previewMetadata(),
      frame: previewFixture(),
      imagePoint: const Offset(40, 20),
      status: PreviewPointStatus.uncertain,
    );
    final reviews = <ManualPreviewPoint>[];
    final deletions = <ManualPreviewPoint>[];
    await tester.pumpWidget(_reviewList(point, reviews, deletions));
    await tester.tap(find.text('16.000 ms'));
    expect(reviews, [point]);
    await tester.tap(find.byTooltip('Delete saved point'));
    expect(deletions, [point]);
  });
}
