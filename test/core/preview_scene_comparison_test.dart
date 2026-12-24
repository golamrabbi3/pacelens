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

PreviewSceneComparison _comparison() {
  final reference = _frame(16000, _pattern);
  return PreviewSceneComparison(reference.identity)..add(reference);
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
    comparison.markUnavailable();
    expect(comparison.finish(1).status, PreviewSceneStatus.unavailable);
    expect(comparison.finish(1).maximumChangedPatches, isNull);
  });

  test('wrong reference or duplicate calibration cannot be used', () {
    final comparison = PreviewSceneComparison(_frame(16000, _pattern).identity)
      ..add(_frame(8000, _pattern));
    expect(comparison.finish(1).status, PreviewSceneStatus.unavailable);
    final duplicate = _comparison()..add(_frame(16000, _pattern));
    expect(duplicate.finish(1).status, PreviewSceneStatus.unavailable);
  });
}
