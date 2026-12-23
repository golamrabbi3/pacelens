import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';

import '../fixtures/preview_fixture.dart';

class _Source implements SelectedVideoFrameSource {
  _Source(this.load, {Future<bool> Function()? capability})
    : capability = capability ?? (() async => true);

  final Future<SelectedVideoFrame> Function(Duration) load;
  final Future<bool> Function() capability;
  final requests = <Duration>[];

  @override
  Future<bool> isSupported() => capability();

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
  }) {
    requests.add(timestamp);
    return load(timestamp);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
}
