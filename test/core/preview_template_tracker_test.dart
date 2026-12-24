import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/services/preview_template_tracker.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';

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

void _patch(Uint8List rgba, int cx, int cy, {int brightness = 0}) {
  for (var i = 0; i < 81; i++) {
    final value = 30 + (i * i * 17 + i * 53) % 171 + brightness;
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
  _Frames(this.first, this.next);
  final SelectedVideoFrame first;
  final Future<SelectedVideoFrame> Function() next;
  final requests = <Duration>[];
  final nextRequested = Completer<void>();

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri, required Duration timestamp, NativePresentationTime? nativeTime,
  }) async {
    requests.add(timestamp);
    if (timestamp == first.timestamp) return first;
    if (!nextRequested.isCompleted) nextRequested.complete();
    return next();
  }
}

class _Index implements VideoTimestampSource {
  @override
  Future<VideoTimestampIndex> load({required Uri videoUri, required Duration duration}) async =>
      VideoTimestampIndex.fromMap({
        'timestampsUs': [8000, 16000, 24000],
        'nativeTimes': [[8000, 1000000], [16000, 1000000], [24000, 1000000]],
      }, duration: duration);
}

Future<(FramePreviewSession, PreviewTrack)> _ready(_Frames source) async {
  final metadata = previewMetadata();
  final session = FramePreviewSession(metadata: metadata, source: source, timestampSource: _Index());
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('matches a translated patch despite uniform brightness shift', () {
    final rgba = _raster();
    _patch(rgba, 62, 34, brightness: 25);
    final result = _tracker.suggest(_seed(), _frame(rgba, time: 16000), _uri);
    expect(result.status, PreviewMatchStatus.matched);
    expect(result.point, const ui.Offset(62.5, 34.5));
    expect(result.correlation, closeTo(1, 1e-10));
    expect(result.margin, greaterThanOrEqualTo(0.08));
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
    expect(track.points.length, 1);
    expect(session.proposalFor(const PreviewTrack.empty()), isNull);
    expect(session.canSuggestNext(track), isFalse);
    session.discardProposal();
    expect(session.proposalFor(track), isNull);
  });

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
