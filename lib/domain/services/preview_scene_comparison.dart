import 'dart:math' as math;

import '../entities/preview_frame_identity.dart';
import '../entities/preview_luma_frame.dart';

enum PreviewSceneStatus { unavailable, insufficientTexture, compared }

/// Fixed-position appearance diagnostics, not a camera-motion estimate.
class PreviewSceneReport {
  const PreviewSceneReport._(
    this.status, this.referencePatchCount, this.comparedFrames,
    this.maximumChangedPatches, this.worstTime,
  );

  final PreviewSceneStatus status;
  final int referencePatchCount;
  final int comparedFrames;
  final int? maximumChangedPatches;
  final Duration? worstTime;
}

/// Calibration-reference comparison. Retains at most 16 small patches,
/// never a reference image or a per-frame history.
class PreviewSceneComparison {
  PreviewSceneComparison(this.reference);

  final PreviewFrameIdentity reference;
  List<_ScenePatch>? _patches;
  bool _failed = false;
  int _compared = 0;
  int _maximumChanged = 0;
  Duration? _worstTime;

  static const _grid = 4;
  static const _radius = 3;
  static const _side = _radius * 2 + 1;
  static const _count = _side * _side;
  static const _minimumPatches = 6;
  static const _minimumDeviation = 8.0;
  static const _changeThreshold = 12.0;

  bool get needsFrame => !_failed && (_patches == null || _hasTexture);
  bool get _hasTexture => (_patches?.length ?? 0) >= _minimumPatches &&
      _patches!.map((patch) => patch.quadrant).toSet().length >= 3;

  void markUnavailable() => _failed = true;

  void add(PreviewLumaFrame frame) {
    if (!needsFrame) return;
    if (_patches == null) {
      if (frame.identity != reference) {
        markUnavailable();
        return;
      }
      _patches = _referencePatches(frame);
      return;
    }
    if (!frame.identity.hasSameRaster(reference) || frame.identity == reference) {
      markUnavailable();
      return;
    }
    _compare(frame);
  }

  List<_ScenePatch> _referencePatches(PreviewLumaFrame frame) {
    if (frame.width < 32 || frame.height < 32) return [];
    final patches = <_ScenePatch>[];
    for (var row = 0; row < _grid; row++) {
      for (var col = 0; col < _grid; col++) {
        final x = (2 * col + 1) * frame.width ~/ (2 * _grid);
        final y = (2 * row + 1) * frame.height ~/ (2 * _grid);
        final pixels = _centred(frame, x, y);
        if (_deviation(pixels) < _minimumDeviation) continue;
        patches.add(_ScenePatch(x, y, row ~/ 2 * 2 + col ~/ 2, pixels));
      }
    }
    return patches;
  }

  static List<double> _centred(PreviewLumaFrame frame, int x, int y) {
    final values = List.generate(_count, (i) =>
      frame.at(x + i % _side - _radius, y + i ~/ _side - _radius),
    );
    final mean = values.reduce((a, b) => a + b) / _count;
    return values.map((value) => value - mean).toList(growable: false);
  }

  static double _deviation(List<double> values) =>
      math.sqrt(values.fold<double>(0, (sum, value) => sum + value * value) / _count);

  bool _changed(_ScenePatch patch, PreviewLumaFrame frame) {
    final current = _centred(frame, patch.x, patch.y);
    final difference = List.generate(_count, (i) => (current[i] - patch.pixels[i]).abs());
    return difference.reduce((a, b) => a + b) / _count > _changeThreshold;
  }

  void _compare(PreviewLumaFrame frame) {
    final changed = _patches!.where((patch) => _changed(patch, frame)).length;
    _compared++;
    if (changed > _maximumChanged) {
      _maximumChanged = changed;
      _worstTime = frame.identity.timestamp;
    }
  }

  PreviewSceneReport finish(int expectedComparisons) {
    final count = _patches?.length ?? 0;
    if (_failed || _patches == null || expectedComparisons < 1) {
      return PreviewSceneReport._(PreviewSceneStatus.unavailable, count, _compared, null, null);
    }
    if (!_hasTexture) {
      return PreviewSceneReport._(PreviewSceneStatus.insufficientTexture, count, 0, null, null);
    }
    if (_compared != expectedComparisons) {
      return PreviewSceneReport._(PreviewSceneStatus.unavailable, count, _compared, null, null);
    }
    return PreviewSceneReport._(PreviewSceneStatus.compared, count, _compared, _maximumChanged, _worstTime);
  }
}

class _ScenePatch {
  const _ScenePatch(this.x, this.y, this.quadrant, this.pixels);

  final int x;
  final int y;
  final int quadrant;
  final List<double> pixels;
}
