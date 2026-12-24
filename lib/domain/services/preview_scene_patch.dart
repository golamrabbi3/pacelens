import 'dart:math' as math;

import '../entities/preview_luma_frame.dart';

/// Small, mean-centred reference patch; never retains the frame.
class PreviewScenePatch {
  PreviewScenePatch.sample(PreviewLumaFrame frame, this.x, this.y, this.quadrant)
      : _pixels = _centred(frame, x, y);

  static const radius = 3;
  static const _side = radius * 2 + 1;
  static const _count = _side * _side;
  static const maximumDifference = 12.0;

  final int x;
  final int y;
  final int quadrant;
  final List<double> _pixels;

  bool get textured =>
      math.sqrt(_pixels.fold<double>(0, (sum, value) => sum + value * value) / _count) >= 8;

  static bool distributed(Iterable<PreviewScenePatch> patches) =>
      patches.length >= 6 && patches.map((patch) => patch.quadrant).toSet().length >= 3;

  bool supportsSearch(PreviewLumaFrame frame, int searchRadius) {
    final margin = radius + searchRadius;
    return x >= margin && y >= margin &&
        x < frame.width - margin && y < frame.height - margin;
  }

  double differenceAt(PreviewLumaFrame frame, int dx, int dy) {
    final cx = x + dx;
    final cy = y + dy;
    final mean = _mean(frame, cx, cy);
    var difference = 0.0;
    for (var i = 0; i < _count; i++) {
      difference += (_pixel(frame, cx, cy, i) - mean - _pixels[i]).abs();
    }
    return difference / _count;
  }

  static List<double> _centred(PreviewLumaFrame frame, int x, int y) {
    final mean = _mean(frame, x, y);
    return List.generate(_count, (i) => _pixel(frame, x, y, i) - mean, growable: false);
  }

  static double _mean(PreviewLumaFrame frame, int x, int y) {
    var sum = 0;
    for (var i = 0; i < _count; i++) {
      sum += _pixel(frame, x, y, i);
    }
    return sum / _count;
  }

  static int _pixel(PreviewLumaFrame frame, int x, int y, int i) =>
      frame.at(x + i % _side - radius, y + i ~/ _side - radius);
}
