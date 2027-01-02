import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/preview_frame_identity.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/preview_motion_candidates.dart';

const _width = 120;
const _height = 80;
const _detector = PreviewMotionCandidates();

// Synthetic luma fixtures, never native observations.
PreviewLumaFrame _frame(int time, List<Rect> patches, {
  int background = 90, int contrast = 160, bool native = true, int width = _width,
  List<int>? nativePair,
}) {
  final bytes = Uint8List(width * _height * 4);
  for (var i = 0; i < width * _height; i++) {
    final point = Offset((i % width).toDouble(), (i ~/ width).toDouble());
    final value = patches.any((rect) => rect.contains(point)) ? contrast : background;
    bytes.setRange(i * 4, i * 4 + 4, [value, value, value, 255]);
  }
  final identity = PreviewFrameIdentity(timestamp: Duration(microseconds: time),
    width: width, height: _height, pngSha256: 'test-$time',
    nativeTime: native ? NativePresentationTime.fromPayload(nativePair ?? [time, 1000000]) : null);
  return PreviewLumaFrame.fromRgba(identity, ByteData.sublistView(bytes));
}

VideoTimestampIndex _index([List<int> times = const [8000, 16000, 24000]]) =>
    VideoTimestampIndex.fromMap({
      'timestampsUs': times,
      'nativeTimes': times.map((time) => [time, 1000000]).toList(),
    }, duration: const Duration(seconds: 1));

Rect _patch(double x, double y) => Rect.fromLTWH(x, y, 4, 4);

PreviewMotionResult _detect(PreviewLumaFrame a, PreviewLumaFrame b, PreviewLumaFrame c,
    {VideoTimestampIndex? index}) =>
    _detector.detect(previous: a, middle: b, next: c, index: index ?? _index());

void main() {
  test('displaced bright patch proposes only the middle region, not old/new ghosts', () {
    final middle = _frame(16000, [_patch(30, 20)]);
    final result = _detect(_frame(8000, [_patch(10, 20)]), middle, _frame(24000, [_patch(50, 20)]));
    expect(result.status, PreviewMotionStatus.candidates);
    expect(result.frame, middle.identity);
    final region = result.regions.single;
    expect(region.centre, const Offset(32, 22));
    expect(region.bounds, _patch(30, 20));
    expect(region.changedPixels, 16);
    expect(result.previousChangeFraction, closeTo(32 / (_width * _height), 1e-12));
  });

  test('returns separate dark regions without assigning identity', () {
    final a = _frame(8000, []);
    final b = _frame(16000, [_patch(10, 10), _patch(70, 30)], contrast: 15);
    final c = _frame(24000, []);
    final result = _detect(a, b, c);
    expect(result.status, PreviewMotionStatus.candidates);
    expect(result.regions.map((region) => region.centre), [const Offset(12, 12), const Offset(72, 32)]);
  });

  test('shared scanner connects diagonal pixels without wrapping rows', () {
    final empty = _frame(8000, []);
    final next = _frame(24000, []);
    final diagonal = _frame(16000, [_patch(10, 10), _patch(14, 14)]);
    expect(_detect(empty, diagonal, next).regions.single.changedPixels, 32);
    final edges = _frame(16000, [_patch(116, 10), _patch(0, 11)]);
    expect(_detect(empty, edges, next).regions.map((region) => region.changedPixels),
      [16, 16]);
  });

  test('rejects global scene change and stationary or opposite-polarity changes', () {
    final empty = _frame(8000, []);
    final bright = _frame(16000, [], background: 160);
    final next = _frame(24000, []);
    expect(_detect(empty, bright, next).status, PreviewMotionStatus.sceneChange);
    expect(_detect(empty, _frame(16000, []), next).status, PreviewMotionStatus.noMotion);
    final patch = _patch(20, 20);
    final rising = _detect(_frame(8000, [patch], contrast: 30),
      _frame(16000, [patch], contrast: 100), _frame(24000, [patch], contrast: 200));
    expect(rising.status, PreviewMotionStatus.noMotion);
  });

  test('rejects candidate overflow rather than selecting an arbitrary region', () {
    final patches = List.generate(13, (i) => _patch(5.0 + (i % 6) * 15.0, 5.0 + (i ~/ 6) * 15.0));
    final result = _detect(_frame(8000, []), _frame(16000, patches), _frame(24000, []));
    expect(result.status, PreviewMotionStatus.tooManyCandidates);
    expect(result.regions, isEmpty);
  });

  test('motion worker rejects an over-limit native gap even with in-range keys', () {
    final a = _frame(8000, [], nativePair: [39999, 5000000]);
    final b = _frame(108000, [_patch(30, 20)]);
    final d = _frame(116000, []);
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [8000, 108000, 116000],
      'nativeTimes': [[39999, 5000000], [108000, 1000000], [116000, 1000000]],
    }, duration: const Duration(seconds: 1));
    expect(_detect(a, b, d, index: index).status, PreviewMotionStatus.incompatible);
  });

  test('requires matching raster, adjacent rational candidates and bounded gaps', () {
    final a = _frame(8000, []);
    final b = _frame(16000, []);
    final c = _frame(24000, []);
    expect(_detect(a, _frame(16000, [], native: false), c).status, PreviewMotionStatus.incompatible);
    expect(_detect(a, _frame(16000, [], width: 100), c).status, PreviewMotionStatus.incompatible);
    expect(_detect(a, b, c, index: _index([8000, 12000, 16000, 24000])).status,
      PreviewMotionStatus.incompatible);
    expect(_detect(a, b, _frame(200000, []), index: _index([8000, 16000, 200000])).status,
      PreviewMotionStatus.incompatible);
    expect(_detect(c, b, a).status, PreviewMotionStatus.incompatible);
  });
}
