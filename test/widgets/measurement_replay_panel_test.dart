import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

// Declarative test registration.
void main() {
  testWidgets('verified marker is read-only; mismatch hides frame and offers retry', (tester) async {
    final frames = _frames();
    final replay = _controller(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    await tester.pumpWidget(_panel(replay));
    _expectReadOnly(tester);
    expect(find.text('Saved time: 8.000 ms'), findsOneWidget);
    await tester.ensureVisible(find.text('Next point'));
    await tester.tap(find.text('Next point'));
    await tester.pumpAndSettle();
    expect(find.byType(FramePreviewViewport), findsNothing);
    expect(find.text('Retry saved point'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
