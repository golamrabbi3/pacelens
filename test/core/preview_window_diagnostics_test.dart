import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_window_diagnostics.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(
  int time, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
  List<int>? nativeTime,
}) => ManualPreviewPoint.create(
  metadata: previewMetadata(),
  frame: previewFixture(actualTimestampUs: time, nativeTime: nativeTime),
  imagePoint: const Offset(40, 20),
  status: status,
);

PreviewTrack _track() => const PreviewTrack.empty()
    .upsert(_point(0))
    .upsert(_point(8000))
    .upsert(_point(12000, status: PreviewPointStatus.uncertain))
    .upsert(_point(17000))
    .upsert(_point(24000, status: PreviewPointStatus.rejected))
    .upsert(_point(32000))
    .upsert(_point(40000));

PreviewTrack _window(PreviewTrack track) => track
    .selectBoundary(track.points[1].frameIdentity, MeasurementBoundary.start)
    .selectBoundary(track.points[5].frameIdentity, MeasurementBoundary.end);

VideoTimestampIndex _index(List<int> values) => VideoTimestampIndex.fromMap(
  {'timestampsUs': values},
  duration: previewMetadata().duration,
);

const _gap = Duration(microseconds: 15000);

void main() {
  test('only complete window has diagnostics; no candidate statistics without scan', () {
    final track = _track();
    expect(PreviewWindowDiagnostics.inspect(track), isNull);
    final partial = track.selectBoundary(track.points[1].frameIdentity, MeasurementBoundary.start);
    expect(PreviewWindowDiagnostics.inspect(partial), isNull);
    final result = PreviewWindowDiagnostics.inspect(_window(track))!;
    expect(result.span, const Duration(microseconds: 24000));
    expect(result.acceptedCount, 3);
    expect(result.uncertainCount, 1);
    expect(result.rejectedCount, 1);
    expect(result.longestAcceptedGap, _gap);
    expect(result.coverage, isNull);
  });

  test('candidate time equality distinguishes accepted, nonaccepted and missing', () {
    final track = _window(_track());
    final index = _index([0, 8000, 12000, 16000, 24000, 32000, 40000]);
    final coverage = PreviewWindowDiagnostics.inspect(track, index: index)!.coverage!;
    expect(coverage.candidates, 5);
    expect(coverage.matchedAccepted, 2);
    expect(coverage.nativeMatchedAccepted, 0);
    expect(coverage.matchedNonAccepted, 2);
    expect(coverage.acceptedOutsideIndex, 1);
    expect(coverage.unannotated, 1);
  });

  test('empty candidate intersection is not unknown coverage', () {
    final result = PreviewWindowDiagnostics.inspect(
      _window(_track()), index: _index([0, 40000]),
    )!;
    expect(result.coverage?.candidates, 0);
    expect(result.coverage?.matchedAccepted, 0);
    expect(result.coverage?.acceptedOutsideIndex, 3);
    expect(result.coverage?.unannotated, 0);
  });

  test('interior review change recomputes gap; boundary demotion clears diagnostics', () {
    final track = _window(_track());
    final rejected = track.upsert(_point(17000, status: PreviewPointStatus.rejected));
    final result = PreviewWindowDiagnostics.inspect(rejected)!;
    expect(result.acceptedCount, 2);
    expect(result.rejectedCount, 2);
    expect(result.longestAcceptedGap, const Duration(microseconds: 24000));
    final demoted = rejected.upsert(_point(8000, status: PreviewPointStatus.uncertain));
    expect(PreviewWindowDiagnostics.inspect(demoted), isNull);
  });

  test('native coverage counts equivalent rational accepted values, not uncertain points', () {
    final track = const PreviewTrack.empty()
      .upsert(_point(33333, nativeTime: [2, 60]))
      .upsert(_point(50000, nativeTime: [1, 20], status: PreviewPointStatus.uncertain))
      .upsert(_point(66667, nativeTime: [4, 60]));
    final window = track
      .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [33333, 50000, 66667], 'nativeTimes': [[1, 30], [1, 20], [2, 30]],
    }, duration: previewMetadata().duration);
    final coverage = PreviewWindowDiagnostics.inspect(window, index: index)!.coverage!;
    expect(coverage.nativeMatchedAccepted, 2);
    expect(coverage.matchedNonAccepted, 1);
  });

  test('rounded collision does not count as a matched candidate', () {
    final track = const PreviewTrack.empty()
      .upsert(_point(33333, nativeTime: [33333, 1000000]))
      .upsert(_point(66667, nativeTime: [2, 30]));
    final window = track
      .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [33333, 66667], 'nativeTimes': [[1, 30], [2, 30]],
    }, duration: previewMetadata().duration);
    final coverage = PreviewWindowDiagnostics.inspect(window, index: index)!.coverage!;
    expect(coverage.matchedAccepted, 1);
    expect(coverage.nativeMatchedAccepted, 1);
    expect(coverage.acceptedOutsideIndex, 1);
    expect(coverage.unannotated, 1);
  });
}
