import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_review_queue.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_window_diagnostics.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';

import '../fixtures/preview_fixture.dart';

Duration _time(int value) => Duration(microseconds: value);

ManualPreviewPoint _point(int time, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
  List<int>? nativeTime,
  bool native = true,
}) =>
    ManualPreviewPoint.create(
      metadata: previewMetadata(),
      frame: previewFixture(actualTimestampUs: time, nativeTime: native ? (nativeTime ?? [time, 1000000]) : null),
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

PreviewTrack _mixedConflictTrack() {
  final mismatch = _point(3000, nativeTime: [30001, 10000000],
    status: PreviewPointStatus.uncertain);
  return _window()
      .upsert(_point(2000, native: false))
      .markGap(PreviewTrackGap(mismatch.videoUri, mismatch.frameIdentity))
      .upsert(mismatch).upsert(_point(4000, nativeTime: [4, 1000]));
}

void _conflictTests() {
  test('native conflicts are deduplicated and excluded from openable candidates', () {
    final track = _mixedConflictTrack();
    final index = _index();
    final queue = PreviewReviewQueue.forWindow(track, index)!;
    expect(queue.nativeConflicts, [_time(2000), _time(3000)]);
    expect(queue.candidates.first, _time(5000));
    expect(queue.canOpen(track, index, _time(3000)), isFalse);
    expect(() => queue.nativeConflicts.clear(), throwsUnsupportedError);
  });

  test('coverage and queue share conflict counts and do not double count a gap', () {
    final track = _mixedConflictTrack();
    final index = _index();
    final queue = PreviewReviewQueue.forWindow(track, index)!;
    final coverage = PreviewWindowDiagnostics.inspect(track, index: index)!.coverage!;
    expect(coverage.conflictingCandidates, queue.nativeConflicts.length);
    expect(coverage.conflictingCandidates, 2);
    expect(coverage.matchedAccepted, 3);
    expect(coverage.matchedUnresolved, 0);
    expect(coverage.unannotated, 9);
  });

  test('removing a conflicting point restores its exact candidate', () {
    final mismatch = _point(2000, nativeTime: [20001, 10000000]);
    final track = _window().upsert(mismatch);
    final index = _index();
    final before = PreviewReviewQueue.forWindow(track, index)!;
    expect(before.nativeConflicts, [_time(2000)]);
    final updated = track.remove(mismatch.frameIdentity);
    final after = PreviewReviewQueue.forWindow(updated, index)!;
    expect(after.nativeConflicts, isEmpty);
    expect(after.candidates.first, _time(2000));
    expect(before.canOpen(updated, index, _time(2000)), isFalse);
  });

  test('window boundary conflicts are shown even though endpoints cannot open', () {
    final track = _window();
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [1000, 14000],
      'nativeTimes': [[10001, 10000000], [14, 1000]],
    }, duration: previewMetadata().duration);
    final queue = PreviewReviewQueue.forWindow(track, index)!;
    expect(queue.nativeConflicts, [_time(1000)]);
    expect(queue.candidates, isEmpty);
  });
}

void main() {
  _conflictTests();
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
