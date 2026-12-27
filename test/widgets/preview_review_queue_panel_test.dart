import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_review_queue.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/features/frame_preview/preview_review_queue_panel.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(int time) => ManualPreviewPoint.create(
  metadata: previewMetadata(),
  frame: previewFixture(actualTimestampUs: time, nativeTime: [time, 1000000]),
  imagePoint: const Offset(40, 20),
  status: PreviewPointStatus.accepted,
);

PreviewReviewQueue _queue() {
  final start = _point(8000);
  final end = _point(24000);
  final track = const PreviewTrack.empty().upsert(start).upsert(end)
      .selectBoundary(start.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(end.frameIdentity, MeasurementBoundary.end);
  final index = VideoTimestampIndex.fromMap({
    'timestampsUs': [8000, 16000, 24000],
    'nativeTimes': [[8000, 1000000], [16000, 1000000], [24000, 1000000]],
  }, duration: previewMetadata().duration);
  return PreviewReviewQueue.forWindow(track, index)!;
}

Widget _panel(PreviewReviewQueue queue, List<Duration> opened, {bool busy = false}) =>
    MaterialApp(home: Scaffold(body: PreviewReviewQueuePanel(
      queue: queue, isBusy: busy, onOpen: opened.add,
    )));

void main() {
  testWidgets('queue only requests selected candidate and blocks while busy', (tester) async {
    final queue = _queue();
    final opened = <Duration>[];
    await tester.pumpWidget(_panel(queue, opened, busy: true));
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed, isNull);
    await tester.pumpWidget(_panel(queue, opened));
    expect(find.text('16.000 ms'), findsOneWidget);
    expect(opened, isEmpty);
    await tester.tap(find.text('16.000 ms'));
    expect(opened, [const Duration(microseconds: 16000)]);
  });
}
