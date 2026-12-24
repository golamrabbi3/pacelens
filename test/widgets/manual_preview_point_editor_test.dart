import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/manual_preview_point_editor.dart';

import '../fixtures/preview_fixture.dart';

PreviewCalibration _calibration() => PreviewCalibration.create(
  metadata: previewMetadata(),
  frame: previewFixture(),
  pointA: const Offset(20, 40),
  pointB: const Offset(100, 40),
  knownDistanceMetres: 8,
);

Widget _editor(DecodedFramePreview preview, List<ManualPreviewPoint> saved) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: ManualPreviewPointEditor(
        metadata: previewMetadata(),
        preview: preview,
        calibration: _calibration(),
        track: const PreviewTrack.empty(),
        onSave: (point) {
          saved.add(point);
          return PreviewTrackWriteStatus.saved;
        },
        onDelete: (_) => false,
      ),
    )));

Future<void> _tapAndSave(WidgetTester tester) async {
  final viewport = tester.getRect(find.byType(FramePreviewViewport));
  await tester.tapAt(viewport.topLeft + const Offset(2, 160));
  await tester.pump();
  expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  await tester.tapAt(viewport.center);
  await tester.pump();
  await tester.ensureVisible(find.text('Save object point'));
  await tester.tap(find.text('Save object point'));
  await tester.pump();
}

void main() {
  testWidgets('saves only a user-placed point against the actual preview', (tester) async {
    final image = (await tester.runAsync(() => DecodedFramePreview.decode(previewFixture())))!;
    addTearDown(image.dispose);
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved));
    await _tapAndSave(tester);
    expect(saved.single.timestamp.inMicroseconds, 16000);
    expect(saved.single.frameIdentity, image.frame.identity);
    expect(saved.single.imagePoint, const Offset(60, 40));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('same timestamp with different imagery disables point placement', (tester) async {
    final image = (await tester.runAsync(() => DecodedFramePreview.decode(alternatePreviewFixture())))!;
    addTearDown(image.dispose);
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved));
    expect(find.textContaining('different imagery'), findsOneWidget);
    expect(find.text('Save object point'), findsNothing);
    expect(tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport)).onPoint, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(saved, isEmpty);
  });

  testWidgets('known and unknown geometry cannot mix even at identical dimensions', (tester) async {
    final image = (await tester.runAsync(
      () => DecodedFramePreview.decode(mappedPreviewFixture(actualTimestampUs: 24000)),
    ))!;
    addTearDown(image.dispose);
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved));
    expect(find.textContaining('geometry or dimensions differ'), findsOneWidget);
    expect(find.text('Save object point'), findsNothing);
    expect(tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport)).onPoint, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(saved, isEmpty);
  });
}
