import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/preview_replay_controller.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_attempt.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_report.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_proposal.dart';

import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_evidence_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';

class _Source implements SelectedVideoFrameSource {
  _Source(this.load, {Future<bool> Function()? capability})
    : capability = capability ?? (() async => true);

  final Future<SelectedVideoFrame> Function(Duration) load;
  final Future<bool> Function() capability;
  final requests = <Duration>[];
  final nativeRequests = <NativePresentationTime?>[];

  @override
  Future<bool> isSupported() => capability();

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  }) {
    requests.add(timestamp);
    nativeRequests.add(nativeTime);
    return load(timestamp);
  }
}

class _TimestampSource implements VideoTimestampSource {
  _TimestampSource(this.read);

  final Future<VideoTimestampIndex> Function() read;
  int requests = 0;

  @override
  Future<VideoTimestampIndex> load({
    required Uri videoUri,
    required Duration duration,
  }) {
    expect(videoUri, previewMetadata().uri);
    expect(duration, previewMetadata().duration);
    requests++;
    return read();
  }
}

Duration _us(int value) => Duration(microseconds: value);

VideoTimestampIndex _index() => VideoTimestampIndex.fromMap(
  {'timestampsUs': [0, 8000, 16000, 32000]},
  duration: previewMetadata().duration,
);

FramePreviewSession _indexedSession(
  _Source source, {
  _TimestampSource? timestamps,
}) => FramePreviewSession(
  metadata: previewMetadata(),
  source: source,
  timestampSource: timestamps ?? _TimestampSource(() async => _index()),
);

LocalVideoStamp _stamp(int size) => LocalVideoStamp(
  resolvedPath: '/tmp/preview.mp4',
  size: size,
  modifiedUs: 1,
  changedUs: 1,
);

FramePreviewSession _stampedSession(
  _Source source,
  LocalVideoStampReader reader, {
  _TimestampSource? timestamps,
}) => FramePreviewSession(
  metadata: previewMetadata(localSource: _stamp(10)),
  source: source,
  timestampSource: timestamps,
  stampReader: reader,
);

// Hold an exact source-stamp preflight without invoking a native decoder.
class _StampGate {
  int _reads = 0;
  int? _holdRead;
  final entered = Completer<void>();
  final released = Completer<LocalVideoStamp>();

  void arm({int after = 1}) => _holdRead = _reads + after;

  Future<LocalVideoStamp> read(Uri uri) async {
    if (++_reads != _holdRead) return _stamp(10);
    entered.complete();
    return released.future;
  }
}

// Synthetic isolated 9x9 textured patch on a constant 120x80 raster.
SelectedVideoFrame _texture(int time) => SelectedVideoFrame.fromMap({
  'actualTimestampUs': time, 'nativeTime': [time, 1000000],
  'width': 120, 'height': 80,
  'pngBytes': base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAHgAAABQCAAAAAD38O5VAAAAw0lEQVR4nO3NvwoBARzA8UuW'
    'Ux7gyJ9SymZUBmU4FrMMFp1JXsBypwzqYrLJDUz+TEopxWKwoCvZPIO6DDd6BsP9LN/PC3yU'
    '5J8oxMTExMTExD/Fj+lh0hgXoqZ0fH7251c9VTGk41pnWco4bs6TjqvuRn0dYztNOv6cQvde'
    'sWvupePEMD1qla3ZVjpe1Fd5ex3WxGP1bXvxtjPISsd+RL/5l6ZhScdBICYmJiYmJiYmJiYm'
    'JiYmJiYmJiYmJiYmJg7CFyC2gy9MyM9kAAAAAElFTkSuQmCC',
  ),
});

// Synthetic predecessor patch shifted ten preview pixels left.
SelectedVideoFrame _shiftedPrior() => SelectedVideoFrame.fromMap({
  'actualTimestampUs': 0, 'nativeTime': [0, 1000000],
  'width': 120, 'height': 80,
  'pngBytes': base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAHgAAABQCAAAAAD38O5VAAAA6klEQVR4nO3WMQsBcRgG8DuR'
    'zcCoLpuulCLDURYTn0BWdbLKxiiDD2ChFBu7lCIDOpIFJRTFUQZGsfgE924vyvOs/+HX8771'
    '9hcl4TsxfckFDBgwYMCAfxA2Gz+1x671MNBcZmocMNH4HhrZsp1z8MThCqLxD8QrhcvHnD+u'
    'eThgYtQvdTNZHKIVt4UDJhqvppFZa+CzKyoHTOxY1qTexeqQnhwuBRfnpYacLuRZXGrUV72a'
    'kmOKXn9wwETjm7O73SX7+wSHSzXmzf/dasCAAQMGDBgwYMCAAQMGDBgwYMCAAQMGDBgw4E/k'
    'DYZSLwjZbZ7/AAAAAElFTkSuQmCC',
  ),
});

_TimestampSource _rationalIndex() => _TimestampSource(() async =>
    VideoTimestampIndex.fromMap({
      'timestampsUs': [0, 8000, 16000],
      'nativeTimes': [[0, 1000000], [8000, 1000000], [16000, 1000000]],
    }, duration: previewMetadata().duration));

Future<PreviewTrack> _seedTrack(FramePreviewSession session, {bool priorGap = false}) async {
  await session.loadTimestampIndex();
  await session.seekCandidate(_us(8000));
  final seed = ManualPreviewPoint.create(
    metadata: session.metadata, frame: session.preview!.frame,
    imagePoint: const Offset(40.5, 20.5), status: PreviewPointStatus.accepted,
  );
  final track = const PreviewTrack.empty().upsert(seed);
  if (!priorGap) return track;
  return track.markGap(PreviewTrackGap(session.metadata.uri, _texture(0).identity));
}

PreviewEvidencePlan _rationalEvidencePlan(FramePreviewSession session) {
  ManualPreviewPoint point(int time) => ManualPreviewPoint.create(
    metadata: session.metadata, frame: _texture(time),
    imagePoint: const Offset(40, 20), status: PreviewPointStatus.accepted,
  );
  final start = point(8000);
  final end = point(16000);
  final track = const PreviewTrack.empty().upsert(start).upsert(end)
      .selectBoundary(start.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(end.frameIdentity, MeasurementBoundary.end);
  return PreviewEvidencePlan.create(metadata: session.metadata,
    calibration: evidenceCalibration(session.metadata, _texture(0)), track: track);
}

// Declarative test registration.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('changed source refuses requests until reimport', () async {
    final source = _Source((_) async => previewFixture());
    final session = _stampedSession(source, (_) async => _stamp(11));
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    await session.seek(_us(16000));
    await session.loadTimestampIndex();
    expect(source.requests, isEmpty);
    expect(session.isSourceInvalidated, isTrue);
    expect(session.error, contains('Reimport'));
    expect(session.preview, isNull);
  });

  test('source change during decode discards returned preview', () async {
    var size = 10;
    final source = _Source((_) async {
      size++;
      return previewFixture();
    });
    final session = _stampedSession(source, (_) async => _stamp(size));
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    expect(source.requests.length, 1);
    expect(session.isSourceInvalidated, isTrue);
    expect(session.preview, isNull);
  });

  test('source change during failed scan discards retained image', () async {
    var size = 10;
    final timestamps = _TimestampSource(() async {
      size++;
      throw MissingPluginException();
    });
    final session = _stampedSession(
      _Source((_) async => previewFixture()),
      (_) async => _stamp(size),
      timestamps: timestamps,
    );
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    expect(session.preview, isNotNull);
    await session.loadTimestampIndex();
    expect(session.isSourceInvalidated, isTrue);
    expect(session.preview, isNull);
    expect(session.timestampIndex, isNull);
    await session.loadTimestampIndex();
    expect(timestamps.requests, 1);
  });

  test('source disappearance invalidates an existing timestamp index', () async {
    var available = true;
    final session = _stampedSession(
      _Source((_) async => previewFixture()),
      (_) async => available ? _stamp(10) : throw const LocalVideoSourceException(),
      timestamps: _TimestampSource(() async => _index()),
    );
    addTearDown(session.dispose);
    await session.loadTimestampIndex();
    expect(session.timestampIndex, isNotNull);
    available = false;
    await session.seekCandidate(_us(16000));
    expect(session.isSourceInvalidated, isTrue);
    expect(session.timestampIndex, isNull);
  });

  test('unsupported channel does not request a frame', () async {
    final source = _Source((_) async => previewFixture(), capability: () async => false);
    final session = FramePreviewSession(metadata: previewMetadata(), source: source);
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    expect(source.requests, isEmpty);
    expect(session.error, contains('unavailable'));
    expect(session.preview, isNull);
  });

  test('rejects concurrent seek rather than queuing previews', () async {
    final pending = Completer<SelectedVideoFrame>();
    final source = _Source((_) => pending.future);
    final session = FramePreviewSession(metadata: previewMetadata(), source: source);
    addTearDown(session.dispose);
    final first = session.seek(const Duration(microseconds: 8001));
    await session.seek(const Duration(microseconds: 24000));
    pending.complete(previewFixture());
    await first;
    expect(source.requests, [const Duration(microseconds: 8001)]);
    expect(session.requestedTime.inMicroseconds, 8001);
    expect(session.preview?.frame.timestamp.inMicroseconds, 16000);
    expect(session.isBusy, isFalse);
  });

  test('failure discards previous frame instead of enabling stale calibration', () async {
    final source = _Source((target) async => target == Duration.zero
        ? previewFixture() : throw PlatformException(code: 'FRAME_PREVIEW_FAILED'));
    final session = FramePreviewSession(metadata: previewMetadata(), source: source);
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    expect(session.preview, isNotNull);
    await session.seek(const Duration(milliseconds: 100));
    expect(session.preview, isNull);
    expect(session.error, isNotNull);
  });

  test('out-of-range actual timestamp is rejected', () async {
    final source = _Source((_) async => previewFixture(actualTimestampUs: 1000000));
    final session = FramePreviewSession(metadata: previewMetadata(), source: source);
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    expect(session.preview, isNull);
    expect(session.error, isNotNull);
  });

  test('dispose before capability completion prevents native work', () async {
    final supported = Completer<bool>();
    final source = _Source((_) async => previewFixture(), capability: () => supported.future);
    final session = FramePreviewSession(metadata: previewMetadata(), source: source);
    final request = session.seek(Duration.zero);
    session.dispose();
    supported.complete(true);
    await request;
    expect(source.requests, isEmpty);
    expect(session.preview, isNull);
  });

  test('out-of-video target does not invoke native decoder', () async {
    final source = _Source((_) async => previewFixture());
    final session = FramePreviewSession(metadata: previewMetadata(), source: source);
    addTearDown(session.dispose);
    await session.seek(const Duration(seconds: 1));
    expect(source.requests, isEmpty);
    expect(session.error, isNotNull);
  });

  test('content URIs are explicitly rejected', () async {
    final source = _Source((_) async => previewFixture());
    final metadata = previewMetadata(uri: Uri.parse('content://media/video/1'));
    final session = FramePreviewSession(metadata: metadata, source: source);
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    expect(source.requests, isEmpty);
    expect(session.error, contains('local video'));
  });

  test('sample scan is opt-in, retains decoded preview and uses actual anchor', () async {
    final timestamps = _TimestampSource(() async => _index());
    final session = _indexedSession(_Source((_) async => previewFixture()), timestamps: timestamps);
    addTearDown(session.dispose);
    await session.seek(_us(8001));
    final retained = session.preview;
    expect(retained, isNotNull);
    expect(timestamps.requests, 0);
    await session.loadTimestampIndex();
    await session.loadTimestampIndex();
    expect(timestamps.requests, 1);
    expect(session.preview, same(retained));
    expect(session.navigationAnchor, _us(16000));
    expect(session.timestampIndex?.nextAfter(session.navigationAnchor), _us(32000));
  });

  test('candidate requires exact native time and never displays mismatch', () async {
    final session = _indexedSession(_Source((_) async => previewFixture()));
    addTearDown(session.dispose);
    await session.loadTimestampIndex();
    await session.seekCandidate(_us(16000));
    expect(session.preview?.frame.timestamp, _us(16000));
    await session.seekCandidate(_us(8000));
    expect(session.preview, isNull);
    expect(session.error, contains('No exact preview'));
    expect(session.navigationAnchor, _us(8000));
    expect(session.timestampIndex, isNotNull);
    await session.seek(_us(8000));
    expect(session.preview?.frame.timestamp, _us(16000));
    expect(session.error, isNull);
  });

  test('noncandidate targets cannot start an exact request', () async {
    final source = _Source((_) async => previewFixture());
    final session = _indexedSession(source);
    addTearDown(session.dispose);
    await expectLater(session.seekCandidate(_us(0)), throwsArgumentError);
    await session.loadTimestampIndex();
    await expectLater(session.seekCandidate(_us(8001)), throwsArgumentError);
    expect(source.requests, isEmpty);
    expect(session.isBusy, isFalse);
  });

  test('index failure preserves frame and permits explicit retry', () async {
    var fail = true;
    final timestamps = _TimestampSource(() async => fail
        ? throw MissingPluginException() : _index());
    final session = _indexedSession(_Source((_) async => previewFixture()), timestamps: timestamps);
    addTearDown(session.dispose);
    await session.seek(Duration.zero);
    final retained = session.preview;
    await session.loadTimestampIndex();
    expect(session.indexError, contains('unavailable'));
    expect(session.preview, same(retained));
    fail = false;
    await session.loadTimestampIndex();
    expect(session.indexError, isNull);
    expect(session.timestampIndex, isNotNull);
  });

  test('index scan and frame retrieval share one outstanding request', () async {
    final pending = Completer<VideoTimestampIndex>();
    final timestamps = _TimestampSource(() => pending.future);
    final source = _Source((_) async => previewFixture());
    final session = _indexedSession(source, timestamps: timestamps);
    addTearDown(session.dispose);
    final scan = session.loadTimestampIndex();
    await session.seek(Duration.zero);
    await session.loadTimestampIndex();
    expect(source.requests, isEmpty);
    expect(timestamps.requests, 1);
    pending.complete(_index());
    await scan;
    expect(session.isBusy, isFalse);
  });

  test('frame retrieval blocks sample scan until completion', () async {
    final pending = Completer<SelectedVideoFrame>();
    final timestamps = _TimestampSource(() async => _index());
    final session = _indexedSession(_Source((_) => pending.future), timestamps: timestamps);
    addTearDown(session.dispose);
    final seek = session.seek(Duration.zero);
    await session.loadTimestampIndex();
    expect(timestamps.requests, 0);
    pending.complete(previewFixture());
    await seek;
    await session.loadTimestampIndex();
    expect(timestamps.requests, 1);
  });

  test('late index result cannot be retained after disposal', () async {
    final pending = Completer<VideoTimestampIndex>();
    final session = _indexedSession(
      _Source((_) async => previewFixture()),
      timestamps: _TimestampSource(() => pending.future),
    );
    final scan = session.loadTimestampIndex();
    session.dispose();
    pending.complete(_index());
    await scan;
    expect(session.timestampIndex, isNull);
  });

  test('indexed seek passes rational time and rejects rounded-time collisions', () async {
    final source = _Source((_) async => previewFixture(
      actualTimestampUs: 33333, nativeTime: [33333, 1000000],
    ));
    final session = _indexedSession(source, timestamps: _TimestampSource(() async =>
      VideoTimestampIndex.fromMap({'timestampsUs': [33333], 'nativeTimes': [[1, 30]]},
        duration: previewMetadata().duration)));
    addTearDown(session.dispose);
    await session.loadTimestampIndex();
    await session.seekCandidate(_us(33333));
    expect(source.nativeRequests.single!.toPayload(), [1, 30]);
    expect(session.preview, isNull);
    expect(session.error, contains('native presentation time'));
  });

  test('saved frame seek reuses the actual rational presentation time', () async {
    final saved = previewFixture(actualTimestampUs: 33333, nativeTime: [1, 30]);
    final source = _Source((_) async => previewFixture(
      actualTimestampUs: 33333, nativeTime: [2, 60],
    ));
    final session = _indexedSession(source);
    addTearDown(session.dispose);
    await session.seekSavedFrame(saved.identity);
    expect(source.nativeRequests.single!.toPayload(), [1, 30]);
    expect(session.preview!.frame.identity, saved.identity);
  });

  test('offered proposal is retained without saving or retaining the track', () async {
    final session = _indexedSession(_Source((time) async => _texture(time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session);
    await session.suggestNext(track, shouldContinue: () => true);
    final proposal = session.proposalFor(track)!;
    final report = PreviewSuggestionReport.capture(session)!;
    final attempt = session.suggestionAttempts.single;
    expect(report.attempts.single, same(attempt));
    expect(attempt.outcome, PreviewSuggestionOutcome.proposed);
    expect(attempt.seedFrame, track.points.single.frameIdentity);
    expect(attempt.seedPoint, track.points.single.imagePoint);
    expect(attempt.requestedNativeTime.toPayload(), [16000, 1000000]);
    expect(attempt.targetFrame, proposal.target);
    expect(attempt.proposedPoint, proposal.point);
    expect(attempt.appearanceEvidence, same(proposal.appearanceEvidence));
    session.discardProposal();
    expect(session.proposalFor(track), isNull);
    expect(session.suggestionAttempts.single, same(attempt));
    expect(PreviewSuggestionReport.capture(session)!.toJson(), report.toJson());
    expect(track.points.length, 1);
  });

  test('first committed proposal correction is bound to its exact execution', () async {
    final session = _indexedSession(_Source((time) async => _texture(time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session);
    await session.suggestNext(track, shouldContinue: () => true);
    final proposal = session.proposalFor(track)!;
    final before = PreviewSuggestionReport.capture(session)!.toJson();
    final point = proposal.recordReview(track, ManualPreviewPoint.create(
      metadata: session.metadata, frame: session.preview!.frame,
      imagePoint: const Offset(41.5, 20.5), status: PreviewPointStatus.accepted,
    ));
    session.recordSavedSuggestionPoint(track, track, point, PreviewSuggestionReviewKind.proposalPoint);
    expect(session.suggestionAttempts.single.disposition, isNull);
    final updated = track.upsert(point);
    session.recordSavedSuggestionPoint(track, updated, point, PreviewSuggestionReviewKind.proposalPoint);
    final recorded = session.suggestionAttempts.single;
    expect(recorded.proposedPoint, proposal.point);
    expect(recorded.disposition?.kind, PreviewSuggestionReviewKind.proposalPoint);
    expect(recorded.disposition?.point, point.imagePoint);
    expect(recorded.disposition?.status, PreviewPointStatus.accepted);
    final oldRow = (jsonDecode(before)['attempts'] as List).single as Map;
    expect(oldRow['humanDisposition'], isNull);
    final newRow = (jsonDecode(PreviewSuggestionReport.capture(session)!.toJson())['attempts'] as List).single as Map;
    expect(newRow['humanDisposition'], {'kind': 'proposalPoint', 'status': 'accepted',
      'previewPoint': [41.5, 20.5]});
    session.discardProposal();
    await session.seekCandidate(_us(8000));
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.suggestionAttempts.first, same(recorded));
    expect(session.suggestionAttempts.last.disposition, isNull);
  });

  test('explicit unresolved save on interruption records no invented point', () async {
    final session = _indexedSession(_Source((time) async => _texture(time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    await session.suggestNext(track, shouldContinue: () => true);
    final gap = PreviewTrackGap(session.metadata.uri, session.preview!.frame.identity);
    session.recordSavedSuggestionGap(track, track, gap);
    expect(session.suggestionAttempts.single.disposition, isNull);
    session.recordSavedSuggestionGap(track, track.markGap(gap), gap);
    final saved = session.suggestionAttempts.single.disposition!;
    expect(saved.kind, PreviewSuggestionReviewKind.unresolved);
    expect(saved.status, isNull);
    expect(saved.point, isNull);
    session.discardProposal();
    expect(session.suggestionAttempts.single.disposition, same(saved));
  });

  test('discarded or stale attempt cannot gain a later manual disposition', () async {
    final session = _indexedSession(_Source((time) async => _texture(time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session);
    await session.suggestNext(track, shouldContinue: () => true);
    final point = ManualPreviewPoint.create(metadata: session.metadata, frame: session.preview!.frame,
      imagePoint: const Offset(41.5, 20.5), status: PreviewPointStatus.rejected);
    session.discardProposal();
    session.recordSavedSuggestionPoint(track, track.upsert(point), point, PreviewSuggestionReviewKind.manualPoint);
    expect(session.suggestionAttempts.single.disposition, isNull);
  });

  test('prior gap interruption records actual target but no proposal', () async {
    final session = _indexedSession(_Source((time) async => _texture(time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    await session.suggestNext(track, shouldContinue: () => true);
    final attempt = session.suggestionAttempts.single;
    expect(attempt.outcome, PreviewSuggestionOutcome.interrupted);
    expect(attempt.interruptionReason, PreviewTrackingInterruptionReason.priorGap);
    expect(attempt.targetFrame, session.preview!.frame.identity);
    expect(attempt.proposedPoint, isNull);
    expect(attempt.appearanceEvidence, isNull);
    expect(attempt.vetoedMatch, isNull);
  });

  test('movement conflict keeps a reciprocal match only as vetoed evidence', () async {
    final session = _stampedSession(
      _Source((time) async => time == Duration.zero ? _shiftedPrior() : _texture(time.inMicroseconds)),
      (_) async => _stamp(10), timestamps: _rationalIndex(),
    );
    addTearDown(session.dispose);
    final seedTrack = await _seedTrack(session);
    final prior = ManualPreviewPoint.create(metadata: session.metadata, frame: _shiftedPrior(),
      imagePoint: const Offset(30.5, 20.5), status: PreviewPointStatus.accepted);
    final track = seedTrack.upsert(prior);
    await session.suggestNext(track, shouldContinue: () => true);
    final attempt = session.suggestionAttempts.single;
    expect(attempt.outcome, PreviewSuggestionOutcome.interrupted);
    expect(attempt.interruptionReason, PreviewTrackingInterruptionReason.movementConflict);
    expect(attempt.proposedPoint, isNull);
    expect(attempt.appearanceEvidence, isNull);
    expect(attempt.vetoedMatch?.point, const Offset(40.5, 20.5));
    expect(attempt.vetoedMatch?.evidence.forwardCorrelation, closeTo(1, 0.001));
    expect(session.proposalFor(track), isNull);
    expect(track.atTimestamp(_us(16000)), isNull);
    session.discardProposal();
    expect(session.suggestionAttempts.single, same(attempt));
    final report = jsonDecode(PreviewSuggestionReport.capture(session)!.toJson()) as Map;
    final row = (report['attempts'] as List).single as Map;
    expect(row['continuityVetoedMatch']['previewPoint'], [40.5, 20.5]);
    expect(row['proposedPreviewPoint'], isNull);
  });

  test('seed failure records requested PTS without inventing target identity', () async {
    final session = _indexedSession(_Source((time) async => previewFixture(
      actualTimestampUs: time.inMicroseconds, nativeTime: [time.inMicroseconds, 1000000])),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session);
    await session.suggestNext(track, shouldContinue: () => true);
    final attempt = session.suggestionAttempts.single;
    expect(attempt.outcome, PreviewSuggestionOutcome.unavailable);
    expect(attempt.requestedTime, _us(16000));
    expect(attempt.targetFrame, isNull);
    expect(attempt.proposedPoint, isNull);
    expect(session.preview!.frame.identity, attempt.seedFrame);
  });

  test('nonexact target does not become a logged decoded target', () async {
    final session = _indexedSession(_Source((time) async =>
      _texture(time == _us(16000) ? 16001 : time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    await session.suggestNext(track, shouldContinue: () => true);
    final attempt = session.suggestionAttempts.single;
    expect(attempt.outcome, PreviewSuggestionOutcome.unavailable);
    expect(attempt.targetFrame, isNull);
    expect(attempt.requestedNativeTime.toPayload(), [16000, 1000000]);
  });

  test('explicit cancellation during target load retains no proposal', () async {
    final pending = Completer<SelectedVideoFrame>();
    final requested = Completer<void>();
    final session = _indexedSession(_Source((time) async {
      if (time == _us(8000)) return _texture(8000);
      requested.complete();
      return pending.future;
    }), timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    final suggestion = session.suggestNext(track, shouldContinue: () => true);
    await requested.future;
    expect(PreviewSuggestionReport.capture(session), isNull);
    session.cancelSuggestion();
    pending.complete(_texture(16000));
    await suggestion;
    final attempt = session.suggestionAttempts.single;
    expect(attempt.outcome, PreviewSuggestionOutcome.cancelled);
    expect(attempt.targetFrame, session.preview!.frame.identity);
    expect(attempt.interruptionReason, isNull);
    expect(attempt.proposedPoint, isNull);
    expect(attempt.vetoedMatch, isNull);
    expect(session.isBusy, isFalse);
  });

  test('pause during paced replay stamp check prevents native dispatch', () async {
    final gate = _StampGate();
    final source = _Source(exactEvidenceFrame);
    final session = _stampedSession(source, gate.read);
    addTearDown(session.dispose);
    final replay = PreviewReplayController(frames: session,
      track: replayTrack(session.metadata), isCurrent: () => true);
    addTearDown(replay.dispose);
    await replay.seek(0);
    expect(replay.hasExactPreview, isTrue);
    replay.play();
    gate.arm();
    final request = replay.seek(1);
    await gate.entered.future.timeout(const Duration(seconds: 5));
    replay.pause();
    gate.released.complete(_stamp(10));
    await request;
    expect(source.requests, [_us(8000)]);
    expect(session.isBusy, isFalse);
    expect(replay.isPlaying, isFalse);
    expect(replay.hasExactPreview, isFalse);
    await replay.seek(1);
    expect(source.requests, [_us(8000), _us(16000)]);
    expect(replay.hasExactPreview, isTrue);
  });

  test('synchronous pause notification prevents initial replay dispatch', () async {
    final source = _Source(exactEvidenceFrame);
    final session = _indexedSession(source);
    addTearDown(session.dispose);
    final replay = PreviewReplayController(frames: session,
      track: replayTrack(session.metadata), isCurrent: () => true);
    addTearDown(replay.dispose);
    replay.addListener(() {
      if (replay.isPlaying) replay.pause();
    });
    replay.play();
    expect(replay.isPlaying, isFalse);
    expect(session.isBusy, isFalse);
    expect(source.requests, isEmpty);
  });

  test('stale replay during capability check prevents native dispatch', () async {
    final entered = Completer<void>();
    final pending = Completer<bool>();
    final source = _Source(exactEvidenceFrame, capability: () {
      entered.complete();
      return pending.future;
    });
    final session = _indexedSession(source);
    addTearDown(session.dispose);
    var current = true;
    final replay = PreviewReplayController(frames: session,
      track: replayTrack(session.metadata), isCurrent: () => current);
    addTearDown(replay.dispose);
    final request = replay.seek(0);
    await entered.future.timeout(const Duration(seconds: 5));
    current = false;
    pending.complete(true);
    await request;
    expect(source.requests, isEmpty);
    expect(replay.hasExactPreview, isFalse);
    expect(session.isBusy, isFalse);
  });

  test('disposed replay during stamp check leaves shared session usable', () async {
    final gate = _StampGate();
    final source = _Source((time) async =>
      previewFixture(actualTimestampUs: time.inMicroseconds));
    final session = _stampedSession(source, gate.read);
    addTearDown(session.dispose);
    final replay = PreviewReplayController(frames: session,
      track: replayTrack(session.metadata), isCurrent: () => true);
    gate.arm();
    final request = replay.seek(0);
    await gate.entered.future.timeout(const Duration(seconds: 5));
    replay.dispose();
    gate.released.complete(_stamp(10));
    await request;
    expect(source.requests, isEmpty);
    expect(session.isBusy, isFalse);
    expect(session.preview, isNull);
    await session.seekSavedFrame(previewFixture(actualTimestampUs: 8000).identity);
    expect(source.requests, [_us(8000)]);
    expect(session.preview?.frame.timestamp, _us(8000));
  });

  test('disposed replay cannot interrupt an already dispatched shared seek', () async {
    final entered = Completer<void>();
    final pending = Completer<SelectedVideoFrame>();
    final source = _Source((_) {
      entered.complete();
      return pending.future;
    });
    final session = _indexedSession(source);
    addTearDown(session.dispose);
    final replay = PreviewReplayController(frames: session,
      track: replayTrack(session.metadata), isCurrent: () => true);
    final request = replay.seek(0);
    await entered.future.timeout(const Duration(seconds: 5));
    replay.dispose();
    expect(session.isBusy, isTrue);
    pending.complete(previewFixture(actualTimestampUs: 8000));
    await request;
    expect(source.requests, [_us(8000)]);
    expect(session.isBusy, isFalse);
    expect(replay.hasExactPreview, isFalse);
    expect(session.preview?.frame.timestamp, _us(8000));
  });

  test('cancel during suggestion capability check prevents native dispatch', () async {
    final entered = Completer<void>();
    final pending = Completer<bool>();
    var hold = false;
    final source = _Source((time) async => _texture(time.inMicroseconds), capability: () {
      if (!hold) return Future.value(true);
      entered.complete();
      return pending.future;
    });
    final session = _indexedSession(source, timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    hold = true;
    final request = session.suggestNext(track, shouldContinue: () => true);
    await entered.future.timeout(const Duration(seconds: 5));
    session.cancelSuggestion();
    pending.complete(true);
    await request;
    expect(source.requests, [_us(8000)]);
    expect(session.suggestionAttempts.single.outcome, PreviewSuggestionOutcome.cancelled);
    expect(session.suggestionAttempts.single.targetFrame, isNull);
    expect(session.isBusy, isFalse);
  });

  test('abandon suggestion during stamp check prevents native dispatch', () async {
    final gate = _StampGate();
    final source = _Source((time) async => _texture(time.inMicroseconds));
    final session = _stampedSession(source, gate.read, timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    gate.arm();
    var current = true;
    final request = session.suggestNext(track, shouldContinue: () => current);
    await gate.entered.future.timeout(const Duration(seconds: 5));
    current = false;
    gate.released.complete(_stamp(10));
    await request;
    expect(source.requests, [_us(8000)]);
    expect(session.suggestionAttempts.single.outcome, PreviewSuggestionOutcome.abandoned);
    expect(session.suggestionAttempts.single.targetFrame, isNull);
    expect(session.isBusy, isFalse);
  });

  test('cancel motion during neighbor stamp check prevents native dispatch', () async {
    final gate = _StampGate();
    final source = _Source((time) async => _texture(time.inMicroseconds));
    final session = _stampedSession(source, gate.read, timestamps: _rationalIndex());
    addTearDown(session.dispose);
    await _seedTrack(session);
    expect(session.canScanMotion, isTrue);
    // Outer scan stamp first, then neighbor preflight.
    gate.arm(after: 2);
    var current = true;
    final request = session.scanMotion(shouldContinue: () => current);
    await gate.entered.future.timeout(const Duration(seconds: 5));
    current = false;
    gate.released.complete(_stamp(10));
    expect(await request, isNull);
    expect(source.requests, [_us(8000)]);
    expect(session.preview?.frame.timestamp, _us(8000));
    expect(session.isBusy, isFalse);
  });

  test('cancel evidence during stamp check prevents dispatch and progress', () async {
    final gate = _StampGate();
    final source = _Source(exactEvidenceFrame);
    final session = _stampedSession(source, gate.read);
    addTearDown(session.dispose);
    gate.arm();
    var current = true;
    final request = session.verifyEvidence(evidencePlan(session.metadata),
      shouldContinue: () => current, onProgress: (_) => fail('Late progress'));
    await gate.entered.future.timeout(const Duration(seconds: 5));
    current = false;
    gate.released.complete(_stamp(10));
    final result = await request;
    expect(source.requests, isEmpty);
    expect(result.status, PreviewEvidenceStatus.interrupted);
    expect(result.checked, 0);
    expect(session.isBusy, isFalse);
  });

  test('cancel archive during stamp check prevents dispatch and writes', () async {
    final gate = _StampGate();
    final source = _Source((time) async => _texture(time.inMicroseconds));
    final session = _stampedSession(source, gate.read);
    addTearDown(session.dispose);
    final plan = _rationalEvidencePlan(session);
    final matched = await session.verifyEvidence(plan,
      shouldContinue: () => true, onProgress: (_) {});
    expect(matched.matchesPlan(plan), isTrue);
    final before = List<Duration>.of(source.requests);
    gate.arm();
    var current = true;
    final request = session.captureEvidencePreviews(plan, matched,
      shouldContinue: () => current, write: (_) async => fail('Late archive write'));
    await gate.entered.future.timeout(const Duration(seconds: 5));
    current = false;
    gate.released.complete(_stamp(10));
    expect(await request, isFalse);
    expect(source.requests, before);
    expect(session.isBusy, isFalse);
  });

  test('abandoned request and invalid preflight do not invent proposals', () async {
    final session = _indexedSession(_Source((time) async => _texture(time.inMicroseconds)),
      timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session);
    await session.suggestNext(track, shouldContinue: () => false);
    expect(session.suggestionAttempts, isEmpty);
    expect(PreviewSuggestionReport.capture(session), isNull);
    var current = true;
    session.addListener(() { if (session.isSuggesting) current = false; });
    await session.suggestNext(track, shouldContinue: () => current);
    expect(session.suggestionAttempts.single.outcome, PreviewSuggestionOutcome.abandoned);
    expect(session.suggestionAttempts.single.targetFrame, isNull);
  });

  test('changed source during target load is logged but does not retain imagery', () async {
    var size = 10;
    final session = _stampedSession(_Source((time) async {
      if (time == _us(16000)) size++;
      return _texture(time.inMicroseconds);
    }), (_) async => _stamp(size), timestamps: _rationalIndex());
    addTearDown(session.dispose);
    final track = await _seedTrack(session, priorGap: true);
    await session.suggestNext(track, shouldContinue: () => true);
    expect(session.isSourceInvalidated, isTrue);
    final attempt = session.suggestionAttempts.single;
    expect(attempt.outcome, PreviewSuggestionOutcome.sourceInvalidated);
    final report = PreviewSuggestionReport.capture(session)!;
    expect(report.sourceInvalidated, isTrue);
    expect(report.attempts.single, same(attempt));
    expect(attempt.targetFrame, isNull);
    expect(attempt.requestedNativeTime.toPayload(), [16000, 1000000]);
  });

  test('ledger preserves immutable prefix snapshots and counts omitted attempts', () {
    final ledger = PreviewSuggestionLedger();
    final attempt = PreviewSuggestionAttempt(
      seedFrame: _texture(8000).identity, seedPoint: const Offset(40, 20),
      requestedTime: _us(16000), requestedNativeTime: NativePresentationTime.fromPayload([16000, 1000000]),
      outcome: PreviewSuggestionOutcome.cancelled,
    );
    expect(ledger.record(attempt), 0);
    final snapshot = ledger.attempts;
    for (var i = 1; i < PreviewSuggestionLedger.capacity; i++) {
      expect(ledger.record(attempt), i);
    }
    expect(ledger.record(attempt), isNull);
    expect(ledger.record(attempt), isNull);
    expect(snapshot, [attempt]);
    expect(() => snapshot.clear(), throwsUnsupportedError);
    expect(ledger.attempts.length, PreviewSuggestionLedger.capacity);
    expect(ledger.omittedCount, 2);
  });

}
