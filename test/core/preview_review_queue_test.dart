import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_review_queue.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';

import '../fixtures/preview_fixture.dart';

Duration _time(int value) => Duration(microseconds: value);

ManualPreviewPoint _point(int time, {PreviewPointStatus status = PreviewPointStatus.accepted}) =>
    ManualPreviewPoint.create(
      metadata: previewMetadata(),
      frame: previewFixture(actualTimestampUs: time, nativeTime: [time, 1000000]),
      imagePoint: const Offset(40, 20),
      status: status,
    );

PreviewTrack _window() {
  final first = _point(1000);
  final last = _point(14000);
  return const PreviewTrack.empty().upsert(first).upsert(last)
      .selectBoundary(first.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(last.frameIdentity, MeasurementBoundary.end);
}

VideoTimestampIndex _index({bool rational = true}) {
  final times = List.generate(16, (i) => i * 1000);
  return VideoTimestampIndex.fromMap({
    'timestampsUs': times,
    if (rational) 'nativeTimes': times.map((time) => [time, 1000000]).toList(),
  }, duration: previewMetadata().duration);
}

void main() {
  test('queue is capped, ordered, excludes bounds and all existing review entries', () {
    final track = _window()
        .upsert(_point(3000, status: PreviewPointStatus.uncertain))
        .markGap(PreviewTrackGap(previewMetadata().uri, _point(5000).frameIdentity));
    final queue = PreviewReviewQueue.forWindow(track, _index())!;
    expect(queue.candidates.map((time) => time.inMicroseconds),
      [2000, 4000, 6000, 7000, 8000, 9000, 10000, 11000]);
    expect(queue.hasMore, isTrue);
    expect(() => queue.candidates.clear(), throwsUnsupportedError);
  });

  test('updated track advances group; stale queue and index cannot navigate', () {
    final track = _window();
    final index = _index();
    final queue = PreviewReviewQueue.forWindow(track, index)!;
    expect(queue.canOpen(track, index, _time(2000)), isTrue);
    expect(queue.canOpen(track, index, _time(14000)), isFalse);
    expect(queue.canOpen(track, _index(), _time(2000)), isFalse);
    final updated = track.upsert(_point(2000));
    expect(queue.canOpen(updated, index, _time(2000)), isFalse);
    final next = PreviewReviewQueue.forWindow(updated, index)!;
    expect(next.candidates.first, _time(3000));
  });

  test('partial window and rounded-only index are not eligible', () {
    expect(PreviewReviewQueue.forWindow(const PreviewTrack.empty(), _index()), isNull);
    expect(PreviewReviewQueue.forWindow(_window(), _index(rational: false)), isNull);
  });

  test('all interior samples reviewed yields empty queue rather than guessed frames', () {
    var track = _window();
    for (var i = 2; i < 14; i++) {
      track = track.upsert(_point(i * 1000));
    }
    final queue = PreviewReviewQueue.forWindow(track, _index())!;
    expect(queue.candidates, isEmpty);
    expect(queue.hasMore, isFalse);
  });
}
