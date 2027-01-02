import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/preview_luma_frame.dart';
import 'package:pacelens/domain/services/preview_scene_comparison.dart';

import '../fixtures/preview_fixture.dart';

PreviewLumaFrame _frame(int time, int Function(int, int) valueAt) {
  final identity = previewFixture(actualTimestampUs: time).identity;
  final rgba = ByteData(identity.width * identity.height * 4);
  for (var y = 0; y < identity.height; y++) {
    for (var x = 0; x < identity.width; x++) {
      final value = valueAt(x, y);
      rgba.setUint32((y * identity.width + x) * 4,
        (value << 24) | (value << 16) | (value << 8) | 255);
    }
  }
  return PreviewLumaFrame.fromRgba(identity, rgba);
}

int _pattern(int x, int y) => (x + y).isEven ? 60 : 180;

PreviewSceneComparison _comparison([int Function(int, int)? pattern]) {
  final reference = _frame(16000, pattern ?? _pattern);
  return PreviewSceneComparison(reference.identity)..add(reference);
}

int _texture(int x, int y) {
  final a = ((x + 31) * 73856093) ^ ((y + 31) * 19349663);
  final b = (a ^ (a >> 13)) * 127;
  return 30 + ((b ^ (b >> 16)) & 127);
}

void main() {
  test('distributed texture compares earlier and later frames to calibration', () {
    final comparison = _comparison()
      ..add(_frame(8000, (x, y) => _pattern(x, y) + 20))
      ..add(_frame(24000, (x, y) => 240 - _pattern(x, y)));
    final report = comparison.finish(2);
    expect(report.status, PreviewSceneStatus.compared);
    expect(report.referencePatchCount, 16);
    expect(report.comparedFrames, 2);
    expect(report.maximumChangedPatches, 16);
    expect(report.worstTime, const Duration(microseconds: 24000));
    expect(report.offsets?.coherentFrames, 0);
    expect(report.offsets?.largestShift, isNull);
  });

  test('localized foreground change reports one patch, not camera displacement', () {
    final comparison = _comparison()
      ..add(_frame(8000, (x, y) => x < 30 && y < 20 ? 240 - _pattern(x, y) : _pattern(x, y)));
    final report = comparison.finish(1);
    expect(report.maximumChangedPatches, 1);
    expect(report.comparedFrames, 1);
  });

  test('unchanged and additive brightness have no changed patches', () {
    final comparison = _comparison()..add(_frame(8000, (x, y) => _pattern(x, y) + 20));
    final report = comparison.finish(1);
    expect(report.status, PreviewSceneStatus.compared);
    expect(report.maximumChangedPatches, 0);
    expect(report.worstTime, isNull);
  });

  test('flat or spatially concentrated texture is insufficient', () {
    for (final pattern in <int Function(int, int)>[
      (_, _) => 100, (x, y) => x < 60 ? _pattern(x, y) : 100,
    ]) {
      final reference = _frame(16000, pattern);
      final comparison = PreviewSceneComparison(reference.identity)..add(reference);
      expect(comparison.needsFrame, isFalse);
      final report = comparison.finish(2);
      expect(report.status, PreviewSceneStatus.insufficientTexture);
      expect(report.maximumChangedPatches, isNull);
      expect(report.comparedFrames, 0);
    }
  });

  test('partial comparison or read failure cannot report a completed check', () {
    final comparison = _comparison()..add(_frame(8000, _pattern));
    expect(comparison.finish(2).status, PreviewSceneStatus.unavailable);
    expect(comparison.finish(2).offsets, isNull);
    comparison.markUnavailable();
    expect(comparison.finish(1).status, PreviewSceneStatus.unavailable);
    expect(comparison.finish(1).maximumChangedPatches, isNull);
  });

  test('coherent translation reports signed preview offsets and largest actual time', () {
    final comparison = _comparison(_texture)
      ..add(_frame(8000, (x, y) => _texture(x - 1, y) + 20))
      ..add(_frame(24000, (x, y) => _texture(x + 2, y - 2)));
    final report = comparison.finish(2);
    expect(report.offsets?.coherentFrames, 2);
    expect(report.offsets?.largestShift, (-2, 2));
    expect(report.offsets?.time, const Duration(microseconds: 24000));
  });

  test('stationary texture with local foreground movement reports zero shift', () {
    final comparison = _comparison(_texture)..add(_frame(8000,
      (x, y) => x < 30 && y < 20 ? _texture(x - 1, y) : _texture(x, y),
    ));
    final report = comparison.finish(1);
    expect(report.offsets?.coherentFrames, 1);
    expect(report.offsets?.largestShift, (0, 0));
  });

  test('split scene motion and boundary shifts withhold translation', () {
    for (final pattern in <int Function(int, int)>[
      (x, y) => x < 60 ? _texture(x - 2, y) : _texture(x + 2, y),
      (x, y) => _texture(x - 3, y),
    ]) {
      final report = (_comparison(_texture)..add(_frame(8000, pattern))).finish(1);
      expect(report.offsets?.coherentFrames, 0);
      expect(report.offsets?.largestShift, isNull);
      expect(report.offsets?.time, isNull);
    }
  });

  test('wrong reference or duplicate calibration cannot be used', () {
    final comparison = PreviewSceneComparison(_frame(16000, _pattern).identity)
      ..add(_frame(8000, _pattern));
    expect(comparison.finish(1).status, PreviewSceneStatus.unavailable);
    final duplicate = _comparison()..add(_frame(16000, _pattern));
    expect(duplicate.finish(1).status, PreviewSceneStatus.unavailable);
  });
}
