import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_frame_identity.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/features/frame_preview/measurement_window_controls.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(int timestamp, {PreviewPointStatus status = PreviewPointStatus.accepted}) =>
    ManualPreviewPoint.create(
      metadata: previewMetadata(),
      frame: previewFixture(actualTimestampUs: timestamp),
      imagePoint: const Offset(40, 20),
      status: status,
    );

PreviewTrack _track() => const PreviewTrack.empty()
    .upsert(_point(8000))
    .upsert(_point(16000, status: PreviewPointStatus.uncertain))
    .upsert(_point(32000));

Widget _controls(
  PreviewTrack track, {
  PreviewFrameIdentity? frame,
  bool busy = false,
  VideoTimestampIndex? index,
  ValueChanged<MeasurementBoundary>? onSelect,
  VoidCallback? onClear,
}) => MaterialApp(
  home: Scaffold(
    body: MeasurementWindowControls(
      track: track,
      timestampIndex: index,
      currentFrame: frame,
      isBusy: busy,
      onSelect: onSelect ?? (_) {},
      onClear: onClear ?? () {},
    ),
  ),
);

bool _enabled(WidgetTester tester, String title) =>
    tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, title)).onPressed != null;

// Declarative test registration.
void main() {
  testWidgets('boundary selection requires current accepted image', (tester) async {
    final track = _track();
    final selections = <MeasurementBoundary>[];
    await tester.pumpWidget(_controls(track, frame: track.points[1].frameIdentity));
    expect(_enabled(tester, 'Set start'), isFalse);
    await tester.pumpWidget(_controls(track, frame: alternatePreviewFixture(actualTimestampUs: 8000).identity));
    expect(_enabled(tester, 'Set start'), isFalse);
    await tester.pumpWidget(_controls(track, frame: track.points.first.frameIdentity, onSelect: selections.add));
    await tester.tap(find.text('Set start'));
    expect(selections, [MeasurementBoundary.start]);
  });

  testWidgets('shows exact selected elapsed time and permits explicit clear', (tester) async {
    final track = _track();
    final selected = track
        .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
        .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);
    var cleared = false;
    await tester.pumpWidget(_controls(selected, frame: track.points.first.frameIdentity, onClear: () => cleared = true));
    expect(find.text('Video-time span: 24.000 ms · 2 accepted points'), findsOneWidget);
    expect(find.text('Longest accepted-point gap: 24.000 ms'), findsOneWidget);
    expect(find.text('Load sample timestamps to compare candidate coverage.'), findsOneWidget);
    expect(_enabled(tester, 'Set end'), isFalse);
    await tester.tap(find.text('Clear window'));
    expect(cleared, isTrue);
  });

  testWidgets('candidate coverage appears after scan and does not imply frame coverage', (tester) async {
    final track = _track();
    final selected = track
        .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
        .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);
    final index = VideoTimestampIndex.fromMap(
      {'timestampsUs': [8000, 16000, 24000]},
      duration: previewMetadata().duration,
    );
    await tester.pumpWidget(_controls(selected, index: index));
    expect(find.text('Candidate times with accepted points: 1 of 3'), findsOneWidget);
    expect(find.text('Accepted points with matching native time values: 0 of 2'), findsOneWidget);
    expect(find.text('Unannotated candidate times: 1 · uncertain/rejected: 1'), findsOneWidget);
    expect(find.text('Accepted times absent or different in index: 1'), findsOneWidget);
    expect(find.text('Candidate matches are not verified decoded-frame coverage.'), findsOneWidget);
  });

  testWidgets('occupied conflicting keys are not presented as unannotated', (tester) async {
    final track = _track();
    final selected = track
        .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
        .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [8000, 16000, 24000],
      'nativeTimes': [[8, 1000], [16, 1000], [24, 1000]],
    }, duration: previewMetadata().duration);
    await tester.pumpWidget(_controls(selected, index: index));
    expect(find.text('Unannotated candidate times: 1 · uncertain/rejected: 0'), findsOneWidget);
    expect(find.text('Candidate times with conflicting native values: 2'), findsOneWidget);
  });

  testWidgets('busy preview prevents boundary changes', (tester) async {
    final track = _track();
    await tester.pumpWidget(_controls(track, frame: track.points.first.frameIdentity, busy: true));
    expect(_enabled(tester, 'Set start'), isFalse);
    expect(_enabled(tester, 'Set end'), isFalse);
  });
}
