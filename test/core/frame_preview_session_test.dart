import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';

import '../fixtures/preview_fixture.dart';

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
}
