import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/preview_motion_candidates.dart';
import 'package:pacelens/domain/services/preview_template_tracker.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/manual_preview_point_editor.dart';
import 'package:pacelens/features/frame_preview/motion_region_overlay.dart';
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
  List<ManualPreviewPoint>? proposalSaved,
  List<PreviewTrackingProposal>? proposalOrigins,
  VideoMetadata? metadata,
  PreviewCalibration? calibration,
  PreviewTrack? track,
  VoidCallback? onReviewNext,
}) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: ManualPreviewPointEditor(
        metadata: metadata ?? previewMetadata(),
        preview: preview,
        calibration: calibration ?? _calibration(),
        track: track ?? const PreviewTrack.empty(),
        onReviewNext: onReviewNext,
        proposal: proposal,
        motionResult: motion,
        onSaveProposal: proposalSaved == null ? null : (origin, point) {
          proposalOrigins?.add(origin);
          proposalSaved.add(point);
          return PreviewTrackWriteStatus.saved;
        },
        onSaveMotion: (_, point) {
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
PreviewLumaFrame _motionLuma(int time, {bool changed = false, bool two = false}) {
  final identity = previewFixture(actualTimestampUs: time, nativeTime: [time, 1000000]).identity;
  final rgba = Uint8List(identity.width * identity.height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    final x = (i ~/ 4) % identity.width;
    final y = (i ~/ 4) ~/ identity.width;
    final first = x >= 40 && x < 44 && y >= 30 && y < 34;
    final second = two && x >= 75 && x < 79 && y >= 50 && y < 54;
    final value = changed && (first || second) ? 220 : 90;
    rgba.setRange(i, i + 4, [value, value, value, 255]);
  }
  return PreviewLumaFrame.fromRgba(identity, ByteData.sublistView(rgba));
}

PreviewMotionResult _motionResult({bool two = false}) => const PreviewMotionCandidates().detect(
  previous: _motionLuma(16000),
  middle: _motionLuma(24000, changed: true, two: two),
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

Finder get _overlay => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is MotionRegionOverlay,
);

MotionRegionOverlay _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_overlay).painter! as MotionRegionOverlay;

void _motionOverlayTests() {
  testWidgets('numbered regions follow zoom and selection without saving', (tester) async {
    final image = await _motionImage(tester);
    final motion = _motionResult(two: true);
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved, motion: motion, motionSaved: saved));
    expect(_painter(tester).result.regions.length, 2);
    expect(_painter(tester).selected, isNull);
    final original = _painter(tester).transform.toViewportRect(motion.regions.first.bounds);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    expect(_painter(tester).transform.toViewportRect(motion.regions.first.bounds).width,
      closeTo(original.width * 2, 1e-8));
    await _chooseRegion(tester);
    expect(_painter(tester).selected, same(motion.regions.first));
    expect(saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('motion overlay refuses a result from a different preview identity', (tester) async {
    final image = await _motionImage(tester);
    final motion = _motionResult();
    final other = (await tester.runAsync(() => DecodedFramePreview.decode(
      previewFixture(actualTimestampUs: 32000, nativeTime: [32000, 1000000]),
    )))!;
    addTearDown(other.dispose);
    await tester.pumpWidget(MaterialApp(home: FramePreviewViewport(preview: image, motionResult: motion)));
    expect(_overlay, findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: FramePreviewViewport(preview: other, motionResult: motion)));
    expect(_overlay, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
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
    expect(_overlay, findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport)).objectPoint, isNull);
    expect(saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}


PreviewTrackingProposal _proposal(DecodedFramePreview image, Offset point) => PreviewTrackingProposal(
  seed: ManualPreviewPoint.create(
    metadata: previewMetadata(), frame: previewFixture(),
    imagePoint: const Offset(50, 40), status: PreviewPointStatus.accepted,
  ),
  target: image.frame.identity,
  point: point,
);

Future<void> _saveDraft(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Save object point'));
  await tester.tap(find.text('Save object point'));
  await tester.pump();
}

void _proposalGuardTests() {
  testWidgets('corrected proposal retains its exact origin rather than manual save', (tester) async {
    final image = await _motionImage(tester);
    final proposal = _proposal(image, const Offset(62, 34));
    final manual = <ManualPreviewPoint>[];
    final suggested = <ManualPreviewPoint>[];
    final origins = <PreviewTrackingProposal>[];
    await tester.pumpWidget(_editor(image, manual, proposal: proposal,
      proposalSaved: suggested, proposalOrigins: origins));
    await tester.tapAt(tester.getRect(find.byType(FramePreviewViewport)).center);
    await tester.pump();
    await _saveDraft(tester);
    expect(origins.single, same(proposal));
    expect(suggested.single.imagePoint, const Offset(60, 40));
    expect(manual, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('same-frame replacement discards old correction and removal clears draft', (tester) async {
    final image = await _motionImage(tester);
    final metadata = previewMetadata();
    final calibration = _calibration();
    final saved = <ManualPreviewPoint>[];
    final first = _proposal(image, const Offset(62, 34));
    final second = _proposal(image, const Offset(71, 35));
    await tester.pumpWidget(_editor(image, saved, proposal: first,
      metadata: metadata, calibration: calibration));
    await tester.tapAt(tester.getRect(find.byType(FramePreviewViewport)).center);
    await tester.pump();
    await tester.pumpWidget(_editor(image, saved, proposal: second,
      metadata: metadata, calibration: calibration));
    expect(tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport)).objectPoint, second.point);
    await tester.pumpWidget(_editor(image, saved, metadata: metadata, calibration: calibration));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('missing proposal writer never falls back to manual persistence', (tester) async {
    final image = await _motionImage(tester);
    final saved = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, saved, proposal: _proposal(image, const Offset(62, 34))));
    await _saveDraft(tester);
    expect(saved, isEmpty);
    expect(find.textContaining('Review changed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('same-frame replacement of motion result clears selected draft', (tester) async {
    final image = await _motionImage(tester);
    final saved = <ManualPreviewPoint>[];
    final metadata = previewMetadata();
    final calibration = _calibration();
    await tester.pumpWidget(_editor(image, saved, motion: _motionResult(),
      metadata: metadata, calibration: calibration));
    await _chooseRegion(tester);
    await tester.pumpWidget(_editor(image, saved, motion: _motionResult(),
      metadata: metadata, calibration: calibration));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void _assistedReviewButtonTests() {
  testWidgets('bounded review starts only from a saved accepted point', (tester) async {
    final image = await _motionImage(tester);
    final metadata = previewMetadata();
    final point = ManualPreviewPoint.create(
      metadata: metadata, frame: image.frame,
      imagePoint: const Offset(42, 32), status: PreviewPointStatus.accepted,
    );
    var started = 0;
    await tester.pumpWidget(_editor(image, [], metadata: metadata,
      onReviewNext: () => started++));
    expect(find.text('Review up to 4 next samples'), findsNothing);
    await tester.pumpWidget(_editor(image, [], metadata: metadata,
      track: const PreviewTrack.empty().upsert(point), onReviewNext: () => started++));
    await tester.ensureVisible(find.text('Review up to 4 next samples'));
    await tester.tap(find.text('Review up to 4 next samples'));
    expect(started, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void main() {
  _assistedReviewButtonTests();
  _proposalGuardTests();
  _motionTests();
  _motionOverlayTests();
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
      point: const Offset(62.5, 34.5),
      appearanceEvidence: const PreviewReciprocalEvidence(
        forwardCorrelation: 0.97, forwardMargin: 0.12,
        reverseCorrelation: 0.94, reverseMargin: 0.09, reverseResidualPixels: 1,
      ),
    );
    final saved = <ManualPreviewPoint>[];
    final manual = <ManualPreviewPoint>[];
    await tester.pumpWidget(_editor(image, manual, proposal: proposal, proposalSaved: saved));
    expect(saved, isEmpty);
    expect(find.textContaining('Not accepted automatically'), findsOneWidget);
    expect(find.textContaining('scores are not identity confidence'), findsOneWidget);
    expect(find.text('Forward correlation: 0.970; peak margin: 0.120'), findsOneWidget);
    expect(find.text('Reverse correlation: 0.940; peak margin: 0.090'), findsOneWidget);
    expect(find.text('Return offset: 1.00 preview px'), findsOneWidget);
    await tester.ensureVisible(find.text('Save object point'));
    await tester.tap(find.text('Save object point'));
    await tester.pump();
    expect(saved.single.status, PreviewPointStatus.uncertain);
    expect(saved.single.imagePoint, proposal.point);
    expect(saved.single.frameIdentity, proposal.target);
    expect(manual, isEmpty);
    await tester.pumpWidget(_editor(image, manual));
    expect(find.textContaining('scores are not identity confidence'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
