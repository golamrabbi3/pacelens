import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_frame_identity.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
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
  ValueChanged<MeasurementBoundary>? onSelect,
  VoidCallback? onClear,
}) => MaterialApp(
  home: Scaffold(
    body: MeasurementWindowControls(
      track: track,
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
    expect(_enabled(tester, 'Set end'), isFalse);
    await tester.tap(find.text('Clear window'));
    expect(cleared, isTrue);
  });

  testWidgets('busy preview prevents boundary changes', (tester) async {
    final track = _track();
    await tester.pumpWidget(_controls(track, frame: track.points.first.frameIdentity, busy: true));
    expect(_enabled(tester, 'Set start'), isFalse);
    expect(_enabled(tester, 'Set end'), isFalse);
  });
}
