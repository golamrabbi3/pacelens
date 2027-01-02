import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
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
  PreviewPointStatus middleStatus = PreviewPointStatus.uncertain,
}) => PreviewReplayController(
  frames: frames,
  track: replayTrack(frames.metadata, middleStatus: middleStatus),
  isCurrent: isCurrent ?? () => true,
);

Future<SelectedVideoFrame> _exact(Duration time) async =>
    previewFixture(actualTimestampUs: time.inMicroseconds);

SelectedVideoFrame _unresolvedFrame() => previewFixture(actualTimestampUs: 12000, nativeTime: [12000, 1000000]);

PreviewReplayController _gapReplay(FramePreviewSession frames) => PreviewReplayController(
  frames: frames,
  track: replayTrack(frames.metadata).markGap(PreviewTrackGap(frames.metadata.uri, _unresolvedFrame().identity)),
  isCurrent: () => true,
);

PreviewTrack _overlappingGapTrack(FramePreviewSession frames) {
  final frame = _unresolvedFrame();
  final gap = PreviewTrackGap(frames.metadata.uri, frame.identity);
  final point = ManualPreviewPoint.create(
    metadata: frames.metadata, frame: frame,
    imagePoint: const Offset(40, 20), status: PreviewPointStatus.uncertain,
  );
  return replayTrack(frames.metadata).markGap(gap).upsert(point);
}

Future<SelectedVideoFrame> _withGap(Duration time) async =>
    time == replayTime(12000) ? _unresolvedFrame() : previewFixture(actualTimestampUs: time.inMicroseconds);

Future<SelectedVideoFrame> _secondMismatch(Duration time) async =>
    time == replayTime(8000)
        ? previewFixture(actualTimestampUs: time.inMicroseconds)
        : alternatePreviewFixture(actualTimestampUs: time.inMicroseconds);

void _expectUnresolved(PreviewReplayController replay) {
  expect(replay.current.isUnresolved, isTrue);
  expect(replay.current.imagePoint, isNull);
  expect(replay.hasExactPreview, isTrue);
}

void _expectPausedNonAccepted(PreviewReplayController replay, PreviewPointStatus status) {
  expect(replay.current.status, status);
  expect(replay.hasExactPreview, isTrue);
  expect(replay.current.imagePoint, isNull);
  expect(replay.canPlay, isFalse);
  expect(replay.isPlaying, isFalse);
}

// Declarative test registration.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replay retains accepted and uncertain dispositions inside the explicit window', () async {
    final source = ReplayTestSource(_exact);
    final frames = _frames(source);
    final replay = _replay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    expect(replay.points.map((point) => point.timestamp), [replayTime(8000), replayTime(24000)]);
    expect(replay.entries.map((entry) => entry.status), [
      PreviewPointStatus.accepted, PreviewPointStatus.uncertain, PreviewPointStatus.accepted,
    ]);
    await replay.seek(0);
    expect(replay.hasExactPreview, isTrue);
    await replay.seek(2);
    expect(replay.hasExactPreview, isTrue);
    expect(source.requests, [replayTime(8000), replayTime(24000)]);
    expect(replay.atEnd, isTrue);
  });

  test('unresolved sample is chronological and cannot carry a marker', () async {
    final source = ReplayTestSource(_withGap);
    final frames = _frames(source);
    final replay = _gapReplay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    expect(replay.entries.map((entry) => entry.timestamp), [replayTime(8000), replayTime(12000), replayTime(16000), replayTime(24000)]);
    await replay.seek(1);
    _expectUnresolved(replay);
    replay.play();
    expect(replay.isPlaying, isFalse);
    await replay.seek(3);
    expect(replay.current.isUnresolved, isFalse);
    expect(source.requests, [replayTime(12000), replayTime(24000)]);
  });

  testWidgets('active review pauses when an exact unresolved sample loads', (tester) async {
    final source = ReplayTestSource(_withGap);
    final frames = _frames(source);
    final replay = _gapReplay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    replay.play();
    await tester.runAsync(() => replay.seek(1));
    await tester.pump(PreviewReplayController.reviewDelay);
    expect(replay.current.isUnresolved, isTrue);
    expect(replay.isPlaying, isFalse);
    expect(source.requests, [replayTime(8000), replayTime(12000)]);
  });

  test('gap takes precedence over a nonaccepted point at the exact same sample', () {
    final frames = _frames(ReplayTestSource(_withGap));
    final replay = PreviewReplayController(
      frames: frames, track: _overlappingGapTrack(frames), isCurrent: () => true,
    );
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    final entries = replay.entries.where((entry) => entry.timestamp == replayTime(12000));
    expect(entries, hasLength(1));
    expect(entries.single.isUnresolved, isTrue);
    expect(entries.single.imagePoint, isNull);
  });

  for (final status in [PreviewPointStatus.uncertain, PreviewPointStatus.rejected]) {
    testWidgets('paced review pauses on exact ${status.name} point without marker', (tester) async {
      final source = ReplayTestSource(_exact);
      final frames = _frames(source);
      final replay = _replay(frames, middleStatus: status);
      addTearDown(frames.dispose);
      addTearDown(replay.dispose);
      await tester.runAsync(() => replay.seek(0));
      replay.play();
      await tester.runAsync(() => replay.seek(1));
      await tester.pump(PreviewReplayController.reviewDelay);
      _expectPausedNonAccepted(replay, status);
      expect(source.requests, [replayTime(8000), replayTime(16000)]);
    });
  }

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
    expect(source.requests, [replayTime(8000), replayTime(16000)]);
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

  testWidgets('busy shared session interrupts a pending review timer', (tester) async {
    final pending = Completer<SelectedVideoFrame>();
    final frames = _frames(ReplayTestSource((time) =>
        time == replayTime(8000) ? _exact(time) : pending.future));
    final replay = _replay(frames);
    addTearDown(frames.dispose);
    addTearDown(replay.dispose);
    await tester.runAsync(() => replay.seek(0));
    replay.play();
    final externalRequest = frames.seek(replayTime(32000));
    await tester.pump(PreviewReplayController.reviewDelay);
    expect((replay.isPlaying, replay.index), (false, 0));
    pending.completeError(StateError('Synthetic decoder failure'));
    await externalRequest;
  });

  for (final target in [8000, 32000]) {
    testWidgets('completed external seek to $target interrupts paced review', (tester) async {
      final source = ReplayTestSource(_exact);
      final frames = _frames(source);
      final replay = _replay(frames);
      addTearDown(frames.dispose);
      addTearDown(replay.dispose);
      await tester.runAsync(() => replay.seek(0));
      replay.play();
      await tester.runAsync(() => frames.seek(replayTime(target)));
      await tester.pump(PreviewReplayController.reviewDelay);
      expect((replay.isPlaying, replay.index), (false, 0));
      expect(source.requests, [replayTime(8000), replayTime(target)]);
      expect(frames.preview?.frame.identity.timestamp, replayTime(target));
    });
  }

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
