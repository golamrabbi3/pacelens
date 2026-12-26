import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/preview_motion_candidates.dart';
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
  PreviewMotionResult? motion,
  List<ManualPreviewPoint>? motionSaved,
}) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: ManualPreviewPointEditor(
        metadata: previewMetadata(),
        preview: preview,
        calibration: _calibration(),
        track: const PreviewTrack.empty(),
        proposal: proposal,
        motionResult: motion,
        onSaveMotion: (point) {
          motionSaved?.add(point);
          return PreviewTrackWriteStatus.saved;
        },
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

// Synthetic luma only: no claim about motion in the fixture PNG.
PreviewLumaFrame _motionLuma(int time, {bool changed = false}) {
  final identity = previewFixture(actualTimestampUs: time, nativeTime: [time, 1000000]).identity;
  final rgba = Uint8List(identity.width * identity.height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    final x = (i ~/ 4) % identity.width;
    final y = (i ~/ 4) ~/ identity.width;
    final value = changed && x >= 40 && x < 44 && y >= 30 && y < 34 ? 220 : 90;
    rgba.setRange(i, i + 4, [value, value, value, 255]);
  }
  return PreviewLumaFrame.fromRgba(identity, ByteData.sublistView(rgba));
}

PreviewMotionResult _motionResult() => const PreviewMotionCandidates().detect(
  previous: _motionLuma(16000),
  middle: _motionLuma(24000, changed: true),
  next: _motionLuma(32000),
  index: VideoTimestampIndex.fromMap({
    'timestampsUs': [16000, 24000, 32000],
    'nativeTimes': [[16000, 1000000], [24000, 1000000], [32000, 1000000]],
  }, duration: const Duration(seconds: 1)),
);

Future<DecodedFramePreview> _motionImage(WidgetTester tester) async {
  final image = (await tester.runAsync(() => DecodedFramePreview.decode(
    previewFixture(actualTimestampUs: 24000, nativeTime: [24000, 1000000]),
  )))!;
  addTearDown(image.dispose);
  return image;
}

Future<void> _chooseRegion(WidgetTester tester) async {
  final region = find.textContaining('Region 1');
  await tester.ensureVisible(region);
  await tester.tap(region);
  await tester.pump();
}

void _motionTests() {
  testWidgets('region selection is a separate uncertain draft until explicitly saved', (tester) async {
    final image = await _motionImage(tester);
    final manual = <ManualPreviewPoint>[];
    final motion = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, manual, motion: _motionResult(), motionSaved: motion));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await _chooseRegion(tester);
    expect(manual, isEmpty);
    expect(motion, isEmpty);
    expect(tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport)).objectPoint,
      const Offset(42, 32));
    await tester.ensureVisible(find.text('Save object point'));
    await tester.tap(find.text('Save object point'));
    await tester.pump();
    expect(motion.single.status, PreviewPointStatus.uncertain);
    expect(motion.single.frameIdentity, image.frame.identity);
    expect(manual, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('invalidated motion context clears the unsaved candidate draft', (tester) async {
    final image = await _motionImage(tester);
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved, motion: _motionResult(), motionSaved: saved));
    await _chooseRegion(tester);
    await tester.pumpWidget(_editor(image, saved));
    expect(find.textContaining('Region 1'), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport)).objectPoint, isNull);
    expect(saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void main() {
  _motionTests();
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
