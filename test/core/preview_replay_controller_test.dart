import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/preview_replay_controller.dart';

import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';

FramePreviewSession _frames(ReplayTestSource source) =>
    FramePreviewSession(metadata: previewMetadata(), source: source);

PreviewReplayController _replay(
  FramePreviewSession frames, {
  bool Function()? isCurrent,
}) => PreviewReplayController(
  frames: frames,
  track: replayTrack(frames.metadata),
  isCurrent: isCurrent ?? () => true,
);

Future<SelectedVideoFrame> _exact(Duration time) async =>
    previewFixture(actualTimestampUs: time.inMicroseconds);

Future<SelectedVideoFrame> _secondMismatch(Duration time) async =>
    time == replayTime(8000)
        ? previewFixture(actualTimestampUs: time.inMicroseconds)
        : alternatePreviewFixture(actualTimestampUs: time.inMicroseconds);

// Declarative test registration.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only accepted points inside explicit window can be replayed', () async {
    final source = ReplayTestSource(_exact);
    final frames = _frames(source);
    final replay = _replay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    expect(replay.points.map((point) => point.timestamp), [replayTime(8000), replayTime(24000)]);
    await replay.seek(0);
    expect(replay.hasExactPreview, isTrue);
    await replay.seek(1);
    expect(replay.hasExactPreview, isTrue);
    expect(source.requests, [replayTime(8000), replayTime(24000)]);
    expect(replay.atEnd, isTrue);
  });

  test('partial or different-video windows are rejected', () {
    final frames = _frames(ReplayTestSource(_exact));
    addTearDown(frames.dispose);
    for (final track in [
      const PreviewTrack.empty(),
      replayTrack(previewMetadata(uri: Uri.file('/tmp/other.mp4'))),
    ]) {
      expect(
        () => PreviewReplayController(frames: frames, track: track, isCurrent: () => true),
        throwsArgumentError,
      );
    }
  });

  test('different PNG at the same time is refused and no old preview survives', () async {
    final frames = _frames(ReplayTestSource(_secondMismatch));
    final replay = _replay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await replay.seek(0);
    expect(replay.hasExactPreview, isTrue);
    await replay.seek(1);
    expect(replay.hasExactPreview, isFalse);
    expect(frames.preview, isNull);
    expect(frames.error, contains('did not match'));
  });

  testWidgets('paced replay pauses at first mismatched frame instead of skipping', (tester) async {
    final source = ReplayTestSource(_secondMismatch);
    final frames = _frames(source);
    final replay = _replay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    replay.play();
    await tester.pump(PreviewReplayController.reviewDelay);
    await tester.pump();
    expect(source.requests, [replayTime(8000), replayTime(24000)]);
    expect(replay.isPlaying, isFalse);
    expect(frames.preview, isNull);
  });

  testWidgets('pause cancels pending review', (tester) async {
    final source = ReplayTestSource(_exact);
    final frames = _frames(source);
    final replay = _replay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    replay.play();
    replay.pause();
    await tester.pump(PreviewReplayController.reviewDelay);
    expect(source.requests.length, 1);
    expect(replay.isPlaying, isFalse);
  });

  testWidgets('stale track cannot advance', (tester) async {
    var current = true;
    final source = ReplayTestSource(_exact);
    final frames = _frames(source);
    final replay = _replay(frames, isCurrent: () => current);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    replay.play();
    current = false;
    await tester.pump(PreviewReplayController.reviewDelay);
    expect(source.requests.length, 1);
    expect(replay.isPlaying, isFalse);
  });

  test('disposal during request cannot retain a frame or restart replay', () async {
    final pending = Completer<SelectedVideoFrame>();
    final source = ReplayTestSource((_) => pending.future);
    final frames = _frames(source);
    final replay = _replay(frames);
    final request = replay.seek(0);
    replay.dispose();
    frames.dispose();
    pending.complete(previewFixture(actualTimestampUs: 8000));
    await request;
    expect(frames.preview, isNull);
    expect(replay.isPlaying, isFalse);
  });
}
