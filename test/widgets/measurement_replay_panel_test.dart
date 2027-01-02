import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/measurement_replay_panel.dart';
import 'package:pacelens/features/frame_preview/preview_replay_controller.dart';

import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';

Widget _panel(PreviewReplayController replay) => MaterialApp(
  home: Scaffold(body: MeasurementReplayPanel(replay: replay, onClose: () {})),
);

PreviewReplayController _controller(FramePreviewSession frames) =>
    PreviewReplayController(
      frames: frames,
      track: replayTrack(frames.metadata),
      isCurrent: () => true,
    );

FramePreviewSession _frames() => FramePreviewSession(
  metadata: previewMetadata(),
  source: ReplayTestSource((time) async => time == replayTime(8000)
      ? previewFixture(actualTimestampUs: 8000)
      : alternatePreviewFixture(actualTimestampUs: 24000)),
);

void _expectReadOnly(WidgetTester tester) {
  final viewport = tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport));
  expect(viewport.objectPoint, const Offset(40, 20));
  expect(viewport.onPoint, isNull);
}

void _expectNonAccepted(WidgetTester tester, PreviewPointStatus status) {
  final viewport = tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport));
  expect(viewport.objectPoint, isNull);
  expect(viewport.onPoint, isNull);
  final label = status == PreviewPointStatus.uncertain ? 'Uncertain sample' : 'Rejected sample';
  expect(find.textContaining(label), findsOneWidget);
  expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
}

// Declarative test registration.
void main() {
  testWidgets('unresolved replay displays exact imagery with no marker or play action', (tester) async {
    final gapFrame = previewFixture(actualTimestampUs: 12000, nativeTime: [12000, 1000000]);
    final metadata = previewMetadata();
    final frames = FramePreviewSession(metadata: metadata, source: ReplayTestSource((_) async => gapFrame));
    final replay = PreviewReplayController(
      frames: frames,
      track: replayTrack(metadata).markGap(PreviewTrackGap(metadata.uri, gapFrame.identity)),
      isCurrent: () => true,
    );
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(1));
    await tester.pumpWidget(_panel(replay));
    final viewport = tester.widget<FramePreviewViewport>(find.byType(FramePreviewViewport));
    expect(viewport.objectPoint, isNull);
    expect(viewport.onPoint, isNull);
    expect(find.textContaining('Unresolved sample'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final status in [PreviewPointStatus.uncertain, PreviewPointStatus.rejected]) {
    testWidgets('exact ${status.name} sample is visible without a marker or play action', (tester) async {
      final metadata = previewMetadata();
      final frames = FramePreviewSession(metadata: metadata,
        source: ReplayTestSource((time) async => previewFixture(actualTimestampUs: time.inMicroseconds)));
      final replay = PreviewReplayController(
        frames: frames, track: replayTrack(metadata, middleStatus: status), isCurrent: () => true);
      addTearDown(frames.dispose);
      addTearDown(replay.dispose);
      await tester.runAsync(() => replay.seek(1));
      await tester.pumpWidget(_panel(replay));
      _expectNonAccepted(tester, status);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('verified marker is read-only; mismatch hides frame and offers retry', (tester) async {
    final frames = _frames();
    final replay = _controller(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    await tester.pumpWidget(_panel(replay));
    _expectReadOnly(tester);
    expect(find.text('Saved time: 8.000 ms'), findsOneWidget);
    await tester.ensureVisible(find.text('Next sample'));
    await tester.tap(find.text('Next sample'));
    await tester.pumpAndSettle();
    expect(find.byType(FramePreviewViewport), findsNothing);
    expect(find.text('Retry saved sample'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
