import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/preview_calibration_editor.dart';

import '../fixtures/preview_fixture.dart';

Widget _editor(DecodedFramePreview preview, bool Function(PreviewCalibration) save, {
  VideoMetadata? metadata, PreviewCalibration? saved,
}) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: PreviewCalibrationEditor(
        metadata: metadata ?? previewMetadata(),
        preview: preview,
        saved: saved,
        onSave: save,
      ),
    )));

Future<void> _placePoints(WidgetTester tester) async {
  final viewport = tester.getRect(find.byType(FramePreviewViewport));
  await tester.tapAt(viewport.topLeft + const Offset(2, 160));
  await tester.pump();
  expect(find.text('Point A placed'), findsNothing);
  await tester.tapAt(viewport.topLeft + Offset(viewport.width * 0.30, 160));
  await tester.pump();
  await tester.tapAt(viewport.topLeft + Offset(viewport.width * 0.70, 160));
  await tester.pump();
  expect(find.text('Point A placed'), findsOneWidget);
  expect(find.text('Point B placed'), findsOneWidget);
}

void _verifySaved(PreviewCalibration? saved) {
  expect(saved?.timestamp.inMicroseconds, 16000);
  expect(saved?.previewSize, const Size(120, 80));
  expect(saved?.calibration.knownDistanceMetres, 8);
}

PreviewCalibration _calibration(VideoMetadata metadata, DecodedFramePreview preview, double distance) =>
    PreviewCalibration.create(
      metadata: metadata, frame: preview.frame,
      pointA: const Offset(10, 20), pointB: const Offset(90, 20),
      knownDistanceMetres: distance,
    );

String _distance(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  testWidgets('letterbox taps are ignored and real preview calibration is saved', (tester) async {
    final preview = (await tester.runAsync(() => DecodedFramePreview.decode(previewFixture())))!;
    addTearDown(preview.dispose);
    PreviewCalibration? saved;
    await tester.pumpWidget(_editor(preview, (draft) {
      saved = draft;
      return true;
    }));
    await _placePoints(tester);
    await tester.enterText(find.byType(TextField), '8');
    await tester.ensureVisible(find.text('Save preview calibration'));
    await tester.tap(find.text('Save preview calibration'));
    await tester.pump();
    _verifySaved(saved);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('external same-frame calibration refreshes the unsaved draft', (tester) async {
    final preview = (await tester.runAsync(() => DecodedFramePreview.decode(previewFixture())))!;
    addTearDown(preview.dispose);
    final metadata = previewMetadata();
    final first = _calibration(metadata, preview, 3);
    final replacement = _calibration(metadata, preview, 8);
    await tester.pumpWidget(_editor(preview, (_) => true, metadata: metadata, saved: first));
    await tester.enterText(find.byType(TextField), '6');
    await tester.pumpWidget(_editor(preview, (_) => true, metadata: metadata, saved: replacement));
    expect(_distance(tester), '8.0');
    expect(find.text('Point A placed'), findsOneWidget);
    await tester.pumpWidget(_editor(preview, (_) => true, metadata: metadata));
    expect(_distance(tester), isEmpty);
    expect(find.text('Point A placed'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('calibration from another frame clears same widget draft', (tester) async {
    final preview = (await tester.runAsync(() => DecodedFramePreview.decode(previewFixture())))!;
    addTearDown(preview.dispose);
    final other = (await tester.runAsync(() => DecodedFramePreview.decode(previewFixture(actualTimestampUs: 24000))))!;
    addTearDown(other.dispose);
    final metadata = previewMetadata();
    await tester.pumpWidget(_editor(preview, (_) => true, metadata: metadata, saved: _calibration(metadata, preview, 3)));
    await tester.pumpWidget(_editor(preview, (_) => true, metadata: metadata, saved: _calibration(metadata, other, 8)));
    expect(_distance(tester), isEmpty);
    expect(find.text('Point A placed'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
