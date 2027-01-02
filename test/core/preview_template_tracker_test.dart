import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/services/preview_continuity_gate.dart';
import 'package:pacelens/domain/services/preview_motion_candidates.dart';
import 'package:pacelens/domain/services/preview_template_tracker.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_proposal.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_worker.dart';

import '../fixtures/preview_fixture.dart';

const _width = 120;
const _height = 80;
const _tracker = PreviewTemplateTracker();
final _uri = previewMetadata().uri;

Uint8List _raster() {
  final rgba = Uint8List(_width * _height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    rgba.setRange(i, i + 4, [90, 90, 90, 255]);
  }
  return rgba;
}

void _patch(Uint8List rgba, int cx, int cy, {
  int brightness = 0, int centreDelta = 0,
}) {
  for (var i = 0; i < 81; i++) {
    final value = 30 + (i * i * 17 + i * 53) % 171 + brightness +
        (i == 40 ? centreDelta : 0);
    final offset = ((cy + i ~/ 9 - 4) * _width + cx + i % 9 - 4) * 4;
    rgba.setRange(offset, offset + 4, [value, value, value, 255]);
  }
}

PreviewLumaFrame _frame(Uint8List rgba, {int time = 8000}) =>
    PreviewLumaFrame.fromRgba(
      previewFixture(actualTimestampUs: time).identity, ByteData.sublistView(rgba),
    );

ManualPreviewPoint _point({PreviewPointStatus status = PreviewPointStatus.accepted}) =>
    ManualPreviewPoint.create(
      metadata: previewMetadata(), frame: previewFixture(actualTimestampUs: 8000),
      imagePoint: const ui.Offset(50.5, 40.5), status: status,
    );

PreviewTemplateSeed _seed() => _tracker.seed(_frame(_seedRaster()), _point());

Uint8List _seedRaster() {
  final rgba = _raster();
  _patch(rgba, 50, 40);
  return rgba;
}

Future<SelectedVideoFrame> _pngFrame(Uint8List rgba, int time) async {
  final result = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, _width, _height, ui.PixelFormat.rgba8888, result.complete);
  final image = await result.future;
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return SelectedVideoFrame.fromMap({
      'actualTimestampUs': time, 'nativeTime': [time, 1000000],
      'width': _width, 'height': _height,
      'pngBytes': png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
    });
  } finally {
    image.dispose();
  }
}

class _Frames implements SelectedVideoFrameSource {
  _Frames(this.first, this.next, {this.previous});
  final SelectedVideoFrame first;
  final Future<SelectedVideoFrame> Function() next;
  final Future<SelectedVideoFrame> Function()? previous;
  final previousRequested = Completer<void>();
  final requests = <Duration>[];
  final nativeRequests = <NativePresentationTime?>[];
  final nextRequested = Completer<void>();

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri, required Duration timestamp, NativePresentationTime? nativeTime,
  }) async {
    requests.add(timestamp);
    nativeRequests.add(nativeTime);
    if (timestamp == first.timestamp) return first;
    if (timestamp < first.timestamp && previous != null) {
      if (!previousRequested.isCompleted) previousRequested.complete();
      return previous!();
    }
    if (!nextRequested.isCompleted) nextRequested.complete();
    return next();
  }
}

class _Index implements VideoTimestampSource {
  const _Index({
    this.times = const [8000, 16000, 24000],
    this.nativeTimes = const [[8000, 1000000], [16000, 1000000], [24000, 1000000]],
  });

  final List<int> times;
  final List<List<int>> nativeTimes;

  @override
  Future<VideoTimestampIndex> load({required Uri videoUri, required Duration duration}) async =>
      VideoTimestampIndex.fromMap({
        'timestampsUs': times,
        'nativeTimes': nativeTimes,
      }, duration: duration);
}

Future<(FramePreviewSession, PreviewTrack)> _ready(_Frames source, {
  PreviewTrackingWorker worker = const PreviewTrackingWorker(),
  MeasurementProfileId profileId = MeasurementProfileId.automatic,
  LocalVideoStamp? stamp,
  VideoTimestampSource timestampSource = const _Index(),
}) async {
  final metadata = previewMetadata(localSource: stamp);
  final session = FramePreviewSession(
    metadata: metadata, source: source, timestampSource: timestampSource, trackingWorker: worker,
    profileId: profileId, stampReader: stamp == null ? null : (_) async => stamp,
  );
  addTearDown(session.dispose);
  await session.seek(source.first.timestamp);
  await session.loadTimestampIndex();
  final point = ManualPreviewPoint.create(metadata: metadata, frame: source.first,
    imagePoint: const ui.Offset(50.5, 40.5), status: PreviewPointStatus.accepted);
  return (session, const PreviewTrack.empty().upsert(point));
}

Future<SelectedVideoFrame> _nextPng({int time = 16000}) {
  final rgba = _raster();
  _patch(rgba, 62, 34);
  return _pngFrame(rgba, time);
}

const _stamp = LocalVideoStamp(
  resolvedPath: '/tmp/preview.mp4', size: 10, modifiedUs: 20, changedUs: 30,
);

Future<FramePreviewSession> _motionReady(
  _Frames source, {
    LocalVideoStampReader? stampReader,
    PreviewTrackingWorker worker = const PreviewTrackingWorker(),
    VideoTimestampSource timestampSource = const _Index(),
  },
) async {
  final session = FramePreviewSession(
    metadata: previewMetadata(localSource: _stamp), source: source,
    timestampSource: timestampSource, stampReader: stampReader ?? (_) async => _stamp,
    trackingWorker: worker,
  );
  addTearDown(session.dispose);
  await session.seek(source.first.timestamp);
  await session.loadTimestampIndex();
  return session;
}

Future<SelectedVideoFrame> _motionPng(int time, int x) {
  final rgba = _raster();
  for (var y = 30; y < 34; y++) {
    for (var i = x; i < x + 4; i++) {
      final offset = (y * _width + i) * 4;
      rgba.setRange(offset, offset + 4, [220, 220, 220, 255]);
    }
  }
  return _pngFrame(rgba, time);
}

class _DelayedWorker extends PreviewTrackingWorker {
  final matchStarted = Completer<void>();
  final motionStarted = Completer<void>();
  final release = Completer<void>();

  @override
  Future<PreviewTemplateMatch> match(
    PreviewTemplateSeed seed, PreviewLumaFrame previous, PreviewLumaFrame target, Uri videoUri,
  ) async {
    matchStarted.complete();
    await release.future;
    return super.match(seed, previous, target, videoUri);
  }

  @override
  Future<PreviewMotionResult> detectMotion(
    PreviewLumaFrame previous, PreviewLumaFrame middle, PreviewLumaFrame next, VideoTimestampIndex index,
  ) async {
    motionStarted.complete();
    await release.future;
    return super.detectMotion(previous, middle, next, index);
  }
}

void _workerTests() {
  test('cancelling an outstanding worker match discards result and retains busy gate', () async {
    final worker = _DelayedWorker();
    final seed = await _pngFrame(_seedRaster(), 8000);
    final source = _Frames(seed, _nextPng);
    final (session, track) = await _ready(source, worker: worker);
    final pending = session.suggestNext(track, shouldContinue: () => true);
    await worker.matchStarted.future.timeout(const Duration(seconds: 5));
    session.cancelSuggestion();
    await session.seek(seed.timestamp);
    expect(session.isBusy, isTrue);
    worker.release.complete();
    await pending;
    expect(session.proposalFor(track), isNull);
    expect(session.isBusy, isFalse);
    expect(source.requests.length, 2);
  });

  test('source mutation during motion worker invalidates result and preview', () async {
    final worker = _DelayedWorker();
    final middle = await _motionPng(16000, 40);
    final neighbors = [await _motionPng(8000, 20), await _motionPng(24000, 60)];
    final source = _Frames(middle, () async => neighbors.removeAt(0));
    var stamp = _stamp;
    final session = await _motionReady(source, worker: worker, stampReader: (_) async => stamp);
    final pending = session.scanMotion(shouldContinue: () => true);
    await worker.motionStarted.future.timeout(const Duration(seconds: 5));
    stamp = const LocalVideoStamp(resolvedPath: '/tmp/preview.mp4', size: 99, modifiedUs: 20, changedUs: 30);
    worker.release.complete();
    expect(await pending, isNull);
    expect(session.isSourceInvalidated, isTrue);
    expect(session.preview, isNull);
    expect(session.isBusy, isFalse);
  });
}

void _exactGapTests() {
  test('seeded assistance refuses an over-limit rational gap before fetching', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final source = _Frames(first, () => throw StateError('Unexpected target'));
    const index = _Index(times: [8000, 108000],
      nativeTimes: [[8000, 1000000], [540001, 5000000]]);
    final (session, track) = await _ready(source, timestampSource: index);
    expect(session.canSuggestNext(track), isFalse);
    await session.suggestNext(track, shouldContinue: () => true);
    expect(source.requests, [first.timestamp]);
    expect(session.preview?.frame.identity, first.identity);
    expect(session.isBusy, isFalse);
  });

  test('seeded assistance allows the exact inclusive gap boundary', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final next = await _nextPng(time: 108000);
    final source = _Frames(first, () async => next);
    const index = _Index(times: [8000, 108000],
      nativeTimes: [[8000, 1000000], [108000, 1000000]]);
    final (session, track) = await _ready(source, timestampSource: index);
    expect(session.canSuggestNext(track), isTrue);
    await session.suggestNext(track, shouldContinue: () => true);
    expect(source.requests, [first.timestamp, next.timestamp]);
    expect(session.proposalFor(track), isNotNull);
  });

  test('motion scan refuses a rounded-in-range but exact over-limit neighbor', () async {
    final middle = await _motionPng(108000, 40);
    final source = _Frames(middle, () => throw StateError('Unexpected neighbor'));
    const index = _Index(times: [8000, 108000, 116000],
      nativeTimes: [[39999, 5000000], [108000, 1000000], [116000, 1000000]]);
    final session = await _motionReady(source, timestampSource: index);
    expect(session.canScanMotion, isFalse);
    expect(await session.scanMotion(shouldContinue: () => true), isNull);
    expect(source.requests, [middle.timestamp]);
    expect(session.preview?.frame.identity, middle.identity);
  });
}

void _motionTests() {
  test('scans exact neighbors sequentially without replacing middle preview', () async {
    final middle = await _motionPng(16000, 40);
    final before = await _motionPng(8000, 20);
    final after = await _motionPng(24000, 60);
    final neighbors = [before, after];
    final source = _Frames(middle, () async => neighbors.removeAt(0));
    final session = await _motionReady(source);
    final revision = session.seekRevision;
    expect(session.canScanMotion, isTrue);
    final result = await session.scanMotion(shouldContinue: () => true);
    expect(result?.status, PreviewMotionStatus.candidates);
    expect(result?.frame, middle.identity);
    expect(result?.regions.single.centre, const ui.Offset(42, 32));
    expect(source.requests, [middle.timestamp, before.timestamp, after.timestamp]);
    expect(source.nativeRequests, [null, before.nativeTime, after.nativeTime]);
    expect(session.preview?.frame.identity, middle.identity);
    expect(session.seekRevision, revision);
    expect(session.isBusy, isFalse);
  });

  test('cancellation holds gate until first reply and skips second neighbor', () async {
    final middle = await _motionPng(16000, 40);
    final before = await _motionPng(8000, 20);
    final reply = Completer<SelectedVideoFrame>();
    final source = _Frames(middle, () => reply.future);
    final session = await _motionReady(source);
    var active = true;
    final pending = session.scanMotion(shouldContinue: () => active);
    await source.nextRequested.future.timeout(const Duration(seconds: 5));
    active = false;
    await session.seek(before.timestamp);
    expect(session.isBusy, isTrue);
    reply.complete(before);
    expect(await pending, isNull);
    expect(source.requests, [middle.timestamp, before.timestamp]);
    expect(session.preview?.frame.identity, middle.identity);
    expect(session.isBusy, isFalse);
  });

  test('rejects wrong native neighbor time and preserves middle', () async {
    final middle = await _motionPng(16000, 40);
    final wrong = previewFixture(actualTimestampUs: 8000);
    final source = _Frames(middle, () async => wrong);
    final session = await _motionReady(source);
    expect(await session.scanMotion(shouldContinue: () => true), isNull);
    expect(session.error, contains('Motion previews'));
    expect(source.requests.length, 2);
    expect(session.preview?.frame.identity, middle.identity);
  });

  test('source mutation during neighbor read invalidates all preview evidence', () async {
    final middle = await _motionPng(16000, 40);
    final before = await _motionPng(8000, 20);
    var stamp = _stamp;
    final source = _Frames(middle, () async {
      stamp = const LocalVideoStamp(
        resolvedPath: '/tmp/preview.mp4', size: 11, modifiedUs: 21, changedUs: 31,
      );
      return before;
    });
    final session = await _motionReady(source, stampReader: (_) async => stamp);
    expect(await session.scanMotion(shouldContinue: () => true), isNull);
    expect(session.isSourceInvalidated, isTrue);
    expect(session.preview, isNull);
    expect(session.timestampIndex, isNull);
    expect(source.requests.length, 2);
  });

  test('edge sample or unchecked local source cannot start a scan', () async {
    final edge = await _motionPng(8000, 20);
    final source = _Frames(edge, () => throw StateError('Unexpected neighbor'));
    final session = await _motionReady(source);
    expect(session.canScanMotion, isFalse);
    expect(await session.scanMotion(shouldContinue: () => true), isNull);
    final middle = await _motionPng(16000, 40);
    final (unchecked, _) = await _ready(_Frames(middle, () async => edge));
    expect(unchecked.canScanMotion, isFalse);
    expect(source.requests.length, 1);
  });
}

Future<(FramePreviewSession, PreviewTrack, ManualPreviewPoint, _Frames)> _continuityReady(
  ui.Offset priorPosition, {
  bool textureless = false, bool changedDigest = false, bool duplicatePrior = false,
  Future<SelectedVideoFrame> Function()? previousReply,
}) async {
  final seed = await _pngFrame(_seedRaster(), 16000);
  final priorRaster = _raster();
  if (!textureless) _patch(priorRaster, priorPosition.dx.floor(), priorPosition.dy.floor());
  if (duplicatePrior) _patch(priorRaster, 70, 46);
  final prior = await _pngFrame(priorRaster, 8000);
  final next = await _nextPng(time: 24000);
  final returned = changedDigest ? previewFixture(actualTimestampUs: 8000, nativeTime: [8000, 1000000]) : prior;
  final source = _Frames(seed, () async => next, previous: previousReply ?? (() async => returned));
  final session = await _motionReady(source);
  final accepted = _acceptedPoint(session, seed, const ui.Offset(50.5, 40.5));
  final previous = _acceptedPoint(session, prior, priorPosition);
  return (session, const PreviewTrack.empty().upsert(previous).upsert(accepted), previous, source);
}

ManualPreviewPoint _acceptedPoint(FramePreviewSession session, SelectedVideoFrame frame, ui.Offset point) =>
    ManualPreviewPoint.create(metadata: session.metadata, frame: frame,
      imagePoint: point, status: PreviewPointStatus.accepted);

void _continuityTests() {
  test('known preceding gap opens exact target for manual review without matching', () async {
    final seed = await _pngFrame(_raster(), 16000);
    final next = await _nextPng(time: 24000);
    final prior = previewFixture(actualTimestampUs: 8000, nativeTime: [8000, 1000000]);
    final source = _Frames(seed, () async => next);
    final session = await _motionReady(source);
    final accepted = _acceptedPoint(session, seed, const ui.Offset(50.5, 40.5));
    final track = const PreviewTrack.empty().upsert(accepted)
        .markGap(PreviewTrackGap(session.metadata.uri, prior.identity));
    await session.suggestNext(track, shouldContinue: () => true);
    final interruption = session.interruptionFor(track);
    expect(interruption?.reason, PreviewTrackingInterruptionReason.priorGap);
    expect(interruption?.target, next.identity);
    expect(session.proposalFor(track), isNull);
    expect(source.requests, [seed.timestamp, next.timestamp]);
    expect(track.points.length, 1);
    expect(track.gaps.length, 1);
  });

  test('cancelling gap recovery during exact fetch retains busy gate and discards interruption', () async {
    final seed = await _pngFrame(_raster(), 16000);
    final prior = previewFixture(actualTimestampUs: 8000, nativeTime: [8000, 1000000]);
    final reply = Completer<SelectedVideoFrame>();
    final source = _Frames(seed, () => reply.future);
    final session = await _motionReady(source);
    final accepted = _acceptedPoint(session, seed, const ui.Offset(50.5, 40.5));
    final track = const PreviewTrack.empty().upsert(accepted)
        .markGap(PreviewTrackGap(session.metadata.uri, prior.identity));
    final pending = session.suggestNext(track, shouldContinue: () => true);
    await source.nextRequested.future.timeout(const Duration(seconds: 5));
    session.cancelSuggestion();
    expect(session.isBusy, isTrue);
    reply.complete(await _nextPng(time: 24000));
    await pending;
    expect(session.interruptionFor(track), isNull);
    expect(session.proposalFor(track), isNull);
    expect(session.isBusy, isFalse);
  });
  test('ambiguous reverse match on exact reviewed link vetoes the next suggestion', () async {
    final (session, track, _, source) = await _continuityReady(
      const ui.Offset(38.5, 46.5), duplicatePrior: true,
    );
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.proposalFor(track), isNull);
    expect(session.suggestionMessage, contains('Earlier reviewed imagery'));
    expect(session.preview?.frame.timestamp, const Duration(microseconds: 24000));
    expect(source.requests.length, 3);
    expect(track.points.length, 2);
  });

  test('changed previous PNG digest blocks identity assistance even with exact time', () async {
    final (session, track, _, source) = await _continuityReady(
      const ui.Offset(38.5, 46.5), changedDigest: true,
    );
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.proposalFor(track), isNull);
    expect(session.suggestionMessage, contains('Earlier reviewed imagery'));
    expect(source.requests.map((time) => time.inMicroseconds), [16000, 8000, 24000]);
  });

  test('exact prior with insufficient appearance evidence cannot be bypassed', () async {
    final (session, track, _, _) = await _continuityReady(
      const ui.Offset(38.5, 46.5), textureless: true,
    );
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.proposalFor(track), isNull);
    expect(session.suggestionMessage, contains('Earlier reviewed imagery'));
    expect(session.preview?.frame.timestamp, const Duration(microseconds: 24000));
  });

  test('cancellation while rereading prior retains busy gate and skips target', () async {
    final reply = Completer<SelectedVideoFrame>();
    final (session, track, _, source) = await _continuityReady(
      const ui.Offset(38.5, 46.5), previousReply: () => reply.future,
    );
    final pending = session.suggestNext(track, shouldContinue: () => true);
    await source.previousRequested.future.timeout(const Duration(seconds: 5));
    session.cancelSuggestion();
    expect(session.isBusy, isTrue);
    reply.complete(previewFixture(actualTimestampUs: 8000, nativeTime: [8000, 1000000]));
    await pending;
    expect(session.proposalFor(track), isNull);
    expect(source.requests.map((time) => time.inMicroseconds), [16000, 8000]);
    expect(session.preview?.frame.timestamp, const Duration(microseconds: 16000));
    expect(session.isBusy, isFalse);
  });

  test('appearance match also checked against two accepted adjacent positions', () async {
    final (session, track, previous, source) = await _continuityReady(const ui.Offset(38.5, 46.5));
    await session.suggestNext(track, shouldContinue: () => true);
    final proposal = session.proposalFor(track)!;
    expect(proposal.point, const ui.Offset(62.5, 34.5));
    expect(proposal.continuity?.status, PreviewContinuityStatus.consistent);
    expect(proposal.continuity?.residualPixels, 0);
    expect(source.requests.map((time) => time.inMicroseconds), [16000, 8000, 24000]);
    expect(source.nativeRequests[1], previous.nativeTime);
    expect(session.proposalFor(track.remove(previous.frameIdentity)), isNull);
    expect(track.points.length, 2);
  });

  test('appearance success cannot override movement veto', () async {
    final (session, track, _, _) = await _continuityReady(const ui.Offset(62.5, 34.5));
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.preview?.frame.timestamp, const Duration(microseconds: 24000));
    expect(session.proposalFor(track), isNull);
    expect(session.suggestionMessage, contains('conflicts with recent movement'));
    expect(track.points.length, 2);
  });
}

void _interruptionTests() {
  test('unmatched exact sample is reviewable without inventing a point', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final missing = await _pngFrame(_raster(), 16000);
    final after = await _nextPng(time: 24000);
    final following = [missing, after];
    final source = _Frames(first, () async => following.removeAt(0));
    final (session, track) = await _ready(source);
    await session.suggestNext(track, shouldContinue: () => true);
    final interruption = session.interruptionFor(track)!;
    expect(interruption.reason, PreviewTrackingInterruptionReason.appearanceUnverified);
    expect(interruption.target, missing.identity);
    expect(session.proposalFor(track), isNull);
    expect(session.canSuggestNext(track), isFalse);
    final next = session.nextAfterInterruption(track, interruption);
    expect(next, after.timestamp);
    await session.seekCandidate(next!);
    expect(session.interruptionFor(track), isNull);
    expect(session.nextAfterInterruption(track, interruption), isNull);
    expect(session.canSuggestNext(track), isFalse);
    expect(track.points.length, 1);
  });

  test('revised track and cancellation invalidate interrupted review', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final missing = await _pngFrame(_raster(), 16000);
    final (session, track) = await _ready(_Frames(first, () async => missing));
    await session.suggestNext(track, shouldContinue: () => true);
    final interruption = session.interruptionFor(track)!;
    final revised = track.remove(first.identity);
    expect(session.interruptionFor(revised), isNull);
    expect(session.nextAfterInterruption(revised, interruption), isNull);
    session.cancelSuggestion();
    expect(session.interruptionFor(track), isNull);
    expect(session.nextAfterInterruption(track, interruption), isNull);
  });
}

Uint8List _denseRaster() {
  final rgba = Uint8List(_width * _height * 4);
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < _width; x++) {
      final value = 30 + (x * x * 13 + y * y * 19 + x * y * 7 + x * 31 + y * 47) % 171;
      final offset = (y * _width + x) * 4;
      rgba.setRange(offset, offset + 4, [value, value, value, 255]);
    }
  }
  return rgba;
}

void _boundedPeakTests() {
  test('dense reciprocal search preserves the separated alternative margin', () {
    final first = _denseRaster();
    _patch(first, 50, 40);
    final previous = _frame(first);
    final next = _denseRaster();
    _patch(next, 62, 34);
    final target = _frame(next, time: 16000);
    final result = _tracker.suggestVerified(_tracker.seed(previous, _point()), previous, target, _uri);
    expect(result.status, PreviewMatchStatus.matched);
    expect(result.point, const ui.Offset(62.5, 34.5));
    expect(result.reciprocalEvidence!.forwardMargin, closeTo(0.6325622239385684, 1e-10));
    expect(result.reciprocalEvidence!.reverseMargin, closeTo(0.6325622239385684, 1e-10));
  });

  test('dense search still refuses two equally strong independent targets', () {
    final first = _denseRaster();
    _patch(first, 50, 40);
    final next = _denseRaster();
    _patch(next, 62, 34);
    _patch(next, 34, 40);
    final seed = _tracker.seed(_frame(first), _point());
    final result = _tracker.suggest(seed, _frame(next, time: 16000), _uri);
    expect(result.status, PreviewMatchStatus.ambiguous);
    expect(result.point, isNull);
  });
}

void _reciprocalScoreTests() {
  test('preserves nonperfect forward and reverse score and margin', () {
    final previous = _frame(_seedRaster());
    final rgba = _raster();
    _patch(rgba, 62, 34, brightness: 25, centreDelta: 30);
    final target = _frame(rgba, time: 16000);
    final result = _tracker.suggestVerified(_tracker.seed(previous, _point()), previous, target, _uri);
    expect(result.status, PreviewMatchStatus.matched);
    expect(result.point, const ui.Offset(62.5, 34.5));
    final evidence = result.reciprocalEvidence!;
    expect(evidence.forwardCorrelation, closeTo(0.9980274614883666, 1e-10));
    expect(evidence.reverseCorrelation, closeTo(0.9980274614883666, 1e-10));
    expect(evidence.forwardMargin, closeTo(0.7180477648123026, 1e-10));
    expect(evidence.reverseMargin, closeTo(0.737903858751541, 1e-10));
    expect(evidence.reverseResidualPixels, 0);
  });

  test('preserves scores for a match one pixel inside the search edge', () {
    final previous = _frame(_seedRaster());
    final rgba = _raster();
    _patch(rgba, 73, 40, brightness: -10, centreDelta: -15);
    final target = _frame(rgba, time: 16000);
    final result = _tracker.suggestVerified(_tracker.seed(previous, _point()), previous, target, _uri);
    expect(result.status, PreviewMatchStatus.matched);
    expect(result.point, const ui.Offset(73.5, 40.5));
    final evidence = result.reciprocalEvidence!;
    expect(evidence.forwardCorrelation, closeTo(0.9995062302764444, 1e-10));
    expect(evidence.reverseCorrelation, closeTo(0.9995062302764444, 1e-10));
    expect(evidence.forwardMargin, closeTo(0.7237830454515598, 1e-10));
    expect(evidence.reverseMargin, closeTo(0.7384927666304328, 1e-10));
    expect(evidence.reverseResidualPixels, 0);
  });
}

void _reverseMatchTests() {
  test('reciprocal match accepts a unique translated patch with brightness shift', () {
    final previous = _frame(_seedRaster());
    final rgba = _raster();
    _patch(rgba, 62, 34, brightness: 25);
    final target = _frame(rgba, time: 16000);
    final result = _tracker.suggestVerified(_tracker.seed(previous, _point()), previous, target, _uri);
    expect(result.status, PreviewMatchStatus.matched);
    expect(result.point, const ui.Offset(62.5, 34.5));
  });

  test('unique forward match is rejected if the reverse search is ambiguous', () {
    final rgba = _seedRaster();
    _patch(rgba, 76, 40);
    final previous = _frame(rgba);
    final next = _raster();
    _patch(next, 62, 34);
    final target = _frame(next, time: 16000);
    final seed = _tracker.seed(previous, _point());
    expect(_tracker.suggest(seed, target, _uri).point, const ui.Offset(62.5, 34.5));
    final result = _tracker.suggestVerified(seed, previous, target, _uri);
    expect(result.status, PreviewMatchStatus.reverseUnverified);
    expect(result.point, isNull);
    expect(result.reciprocalEvidence, isNull);
  });

  test('reverse verification requires the exact seed identity', () {
    final previous = _frame(_seedRaster(), time: 12000);
    final target = _frame(_seedRaster(), time: 16000);
    final result = _tracker.suggestVerified(_seed(), previous, target, _uri);
    expect(result.status, PreviewMatchStatus.incompatible);
    expect(result.point, isNull);
  });

  test('reverse ambiguity keeps next exact preview but offers no proposal', () async {
    final raster = _seedRaster();
    _patch(raster, 76, 40);
    final first = await _pngFrame(raster, 8000);
    final next = await _nextPng();
    final source = _Frames(first, () async => next);
    final (session, track) = await _ready(source);
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.preview?.frame.identity, next.identity);
    expect(session.proposalFor(track), isNull);
    expect(session.suggestionMessage, contains('matched back uniquely'));
    expect(source.requests, [first.timestamp, next.timestamp]);
    expect(track.points.length, 1);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _reverseMatchTests();
  _reciprocalScoreTests();
  _boundedPeakTests();
  _interruptionTests();
  _motionTests();
  _exactGapTests();
  _workerTests();
  _continuityTests();

  test('matches a translated patch despite uniform brightness shift', () {
    final rgba = _raster();
    _patch(rgba, 62, 34, brightness: 25);
    final result = _tracker.suggest(_seed(), _frame(rgba, time: 16000), _uri);
    expect(result.status, PreviewMatchStatus.matched);
    expect(result.point, const ui.Offset(62.5, 34.5));
    expect(result.correlation, closeTo(1, 1e-10));
    expect(result.margin, greaterThanOrEqualTo(0.08));
    expect(result.reciprocalEvidence, isNull);
  });

  test('refuses repeated identical targets instead of switching identities', () {
    final rgba = _raster();
    _patch(rgba, 34, 40);
    _patch(rgba, 65, 40);
    final result = _tracker.suggest(_seed(), _frame(rgba, time: 16000), _uri);
    expect(result.status, PreviewMatchStatus.ambiguous);
    expect(result.point, isNull);
  });

  test('missing texture and search boundary produce no point', () {
    final empty = _tracker.suggest(_seed(), _frame(_raster(), time: 16000), _uri);
    expect(empty.status, PreviewMatchStatus.noMatch);
    final edge = _raster();
    _patch(edge, 74, 40);
    expect(_tracker.suggest(_seed(), _frame(edge, time: 16000), _uri).status,
      PreviewMatchStatus.searchBoundary);
    expect(() => _tracker.seed(_frame(_raster()), _point()), throwsFormatException);
  });

  test('requires accepted exact seed and compatible forward time/source', () {
    final seedFrame = _frame(_seedRaster());
    expect(() => _tracker.seed(seedFrame, _point(status: PreviewPointStatus.uncertain)), throwsFormatException);
    final wrongTime = _frame(_seedRaster(), time: 16000);
    expect(() => _tracker.seed(wrongTime, _point()), throwsFormatException);
    final seed = _seed();
    expect(_tracker.suggest(seed, seedFrame, _uri).status, PreviewMatchStatus.incompatible);
    expect(_tracker.suggest(seed, _frame(_raster(), time: 120000), _uri).status, PreviewMatchStatus.incompatible);
    expect(_tracker.suggest(seed, wrongTime, Uri.file('/tmp/other.mp4')).status, PreviewMatchStatus.incompatible);
  });

  test('rejects malformed buffers and translucent input', () {
    final identity = previewFixture().identity;
    expect(() => PreviewLumaFrame.fromRgba(identity, ByteData(1)), throwsFormatException);
    final rgba = _raster()..[3] = 0;
    expect(() => PreviewLumaFrame.fromRgba(identity, ByteData.sublistView(rgba)), throwsFormatException);
  });

  test('reads actual decoded PNG pixels for one-step appearance proposal', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final rgba = _raster();
    _patch(rgba, 62, 34);
    final next = await _pngFrame(rgba, 16000);
    final decoded = await DecodedFramePreview.decode(first);
    addTearDown(decoded.dispose);
    final target = await DecodedFramePreview.decode(next);
    addTearDown(target.dispose);
    final point = ManualPreviewPoint.create(metadata: previewMetadata(), frame: first,
      imagePoint: const ui.Offset(50.5, 40.5), status: PreviewPointStatus.accepted);
    final seed = _tracker.seed(await decoded.readLuma(), point);
    expect(_tracker.suggest(seed, await target.readLuma(), _uri).point, const ui.Offset(62.5, 34.5));
  });

  test('one exact next-candidate proposal remains separate from saved annotations', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final next = await _nextPng();
    final source = _Frames(first, () async => next);
    final (session, track) = await _ready(source);
    expect(session.canSuggestNext(track), isTrue);
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.preview!.frame.identity, next.identity);
    expect(session.proposalFor(track)!.point, const ui.Offset(62.5, 34.5));
    expect(session.proposalFor(track)!.continuity?.status, PreviewContinuityStatus.appearanceOnly);
    final evidence = session.proposalFor(track)!.appearanceEvidence!;
    expect(evidence.forwardCorrelation, closeTo(1, 1e-10));
    expect(evidence.reverseCorrelation, closeTo(1, 1e-10));
    expect(evidence.forwardMargin, greaterThanOrEqualTo(0.08));
    expect(evidence.reverseMargin, greaterThanOrEqualTo(0.08));
    expect(evidence.reverseResidualPixels, 0);
    expect(track.points.length, 1);
    expect(session.proposalFor(const PreviewTrack.empty()), isNull);
    expect(session.canSuggestNext(track), isFalse);
    session.discardProposal();
    expect(session.proposalFor(track), isNull);
  });

  for (final profile in MeasurementProfile.forMode(MeasurementDetectionMode.specialized)) {
    test('${profile.id.name} shares the reviewed seed matcher without accepting a point', () async {
      final first = await _pngFrame(_seedRaster(), 8000);
      final next = await _nextPng();
      final source = _Frames(first, () async => next);
      final (session, track) = await _ready(source, profileId: profile.id, stamp: _stamp);
      expect(session.canScanMotion, isFalse);
      expect(session.canSuggestNext(track), isTrue);
      await session.suggestNext(track, shouldContinue: () => true);
      expect(session.preview?.frame.identity, next.identity);
      expect(session.proposalFor(track)?.point, const ui.Offset(62.5, 34.5));
      expect(track.points.length, 1);
      expect(source.requests, [first.timestamp, next.timestamp]);
    });
  }

  test('cancellation retains busy gate until native reply and discards proposal', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final next = await _nextPng();
    final reply = Completer<SelectedVideoFrame>();
    final source = _Frames(first, () => reply.future);
    final (session, track) = await _ready(source);
    final pending = session.suggestNext(track, shouldContinue: () => true);
    await source.nextRequested.future.timeout(const Duration(seconds: 5));
    session.cancelSuggestion();
    await session.seek(const Duration(microseconds: 24000));
    expect(session.isBusy, isTrue);
    expect(source.requests.length, 2);
    reply.complete(next);
    await pending;
    expect(session.proposalFor(track), isNull);
    expect(session.isBusy, isFalse);
  });

  test('mismatched exact target cannot produce proposals', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final source = _Frames(first, () => _nextPng(time: 24000));
    final (session, track) = await _ready(source);
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.preview, isNull);
    expect(session.proposalFor(track), isNull);
    expect(session.error, contains('exact preview'));
  });

  test('snapshot invalidation during native request refuses late match', () async {
    final first = await _pngFrame(_seedRaster(), 8000);
    final next = await _nextPng();
    final reply = Completer<SelectedVideoFrame>();
    final source = _Frames(first, () => reply.future);
    final (session, track) = await _ready(source);
    var current = true;
    final pending = session.suggestNext(track, shouldContinue: () => current);
    await source.nextRequested.future.timeout(const Duration(seconds: 5));
    current = false;
    reply.complete(next);
    await pending;
    expect(session.proposalFor(track), isNull);
    expect(session.isBusy, isFalse);
  });
}
