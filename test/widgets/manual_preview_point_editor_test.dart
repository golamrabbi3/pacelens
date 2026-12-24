import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/manual_preview_point_editor.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_proposal.dart';

import '../fixtures/preview_fixture.dart';

PreviewCalibration _calibration() => PreviewCalibration.create(
  metadata: previewMetadata(),
  frame: previewFixture(),
  pointA: const Offset(20, 40),
  pointB: const Offset(100, 40),
  knownDistanceMetres: 8,
);

Widget _editor(DecodedFramePreview preview, List<ManualPreviewPoint> saved, {
  PreviewTrackingProposal? proposal,
}) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: ManualPreviewPointEditor(
        metadata: previewMetadata(),
        preview: preview,
        calibration: _calibration(),
        track: const PreviewTrack.empty(),
        proposal: proposal,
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

  testWidgets('suggested coordinate is only saved by explicit review as uncertain by default', (tester) async {
    final image = (await tester.runAsync(() => DecodedFramePreview.decode(previewFixture(
      actualTimestampUs: 24000,
    ))))!;
    addTearDown(image.dispose);
    final seed = ManualPreviewPoint.create(
      metadata: previewMetadata(), frame: previewFixture(),
      imagePoint: const Offset(50, 40), status: PreviewPointStatus.accepted,
    );
    final proposal = PreviewTrackingProposal(seed: seed, target: image.frame.identity,
      point: const Offset(62.5, 34.5));
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved, proposal: proposal));
    expect(saved, isEmpty);
    expect(find.textContaining('Not accepted automatically'), findsOneWidget);
    await tester.ensureVisible(find.text('Save object point'));
    await tester.tap(find.text('Save object point'));
    await tester.pump();
    expect(saved.single.status, PreviewPointStatus.uncertain);
    expect(saved.single.imagePoint, proposal.point);
    expect(saved.single.frameIdentity, proposal.target);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
