import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/preview_calibration_editor.dart';

import '../fixtures/preview_fixture.dart';

Widget _editor(DecodedFramePreview preview, bool Function(PreviewCalibration) save) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: PreviewCalibrationEditor(
        metadata: previewMetadata(),
        preview: preview,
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
}
