import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_review_queue.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/features/frame_preview/preview_review_queue_panel.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(int time, {List<int>? nativeTime}) => ManualPreviewPoint.create(
  metadata: previewMetadata(),
  frame: previewFixture(actualTimestampUs: time, nativeTime: nativeTime ?? [time, 1000000]),
  imagePoint: const Offset(40, 20),
  status: PreviewPointStatus.accepted,
);

PreviewReviewQueue _queue({bool conflict = false}) {
  final start = _point(8000);
  final end = _point(24000);
  var track = const PreviewTrack.empty().upsert(start).upsert(end)
      .selectBoundary(start.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(end.frameIdentity, MeasurementBoundary.end);
  if (conflict) track = track.upsert(_point(16000, nativeTime: [160001, 10000000]));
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
  testWidgets('blocked native timestamp does not appear as a completed queue', (tester) async {
    final opened = <Duration>[];
    await tester.pumpWidget(_panel(_queue(conflict: true), opened));
    expect(find.textContaining('Conflicting saved native timestamps (1): 16.000 ms'), findsOneWidget);
    expect(find.text('No remaining unannotated indexed samples in this window.'), findsNothing);
    expect(find.text('No other unannotated indexed samples can be opened.'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(opened, isEmpty);
  });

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
