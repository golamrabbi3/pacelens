import 'dart:math' as math;
import 'dart:typed_data';

import 'connected_motion_regions.dart';

enum MotionPlaneEncoding { luma, bgra }

class MotionFrame {
  const MotionFrame({
    required this.width,
    required this.height,
    required this.gridWidth,
    required this.gridHeight,
    required this.step,
    required this.values,
    this.encoding,
  });

  static const maximumGridSide = 320;

  final int width;
  final int height;
  final int gridWidth;
  final int gridHeight;
  final int step;
  final Uint8List values;
  final MotionPlaneEncoding? encoding;

  bool get isValid => width > 0 && height > 0 && step > 0 &&
      gridWidth > 0 && gridWidth <= maximumGridSide &&
      gridHeight > 0 && gridHeight <= maximumGridSide &&
      values.length == gridWidth * gridHeight;

  bool matches(MotionFrame other) {
    return width == other.width &&
        height == other.height &&
        gridWidth == other.gridWidth &&
        gridHeight == other.gridHeight &&
        step == other.step &&
        encoding == other.encoding &&
        values.length == other.values.length;
  }
}

class MotionSample {
  const MotionSample({
    required this.x,
    required this.leftX,
    required this.rightX,
    required this.coverage,
  });

  final double x;
  final double leftX;
  final double rightX;
  final double coverage;
}

/// Two-frame local changed-region observation, not target identification.
class LiveMotionTracker {
  const LiveMotionTracker({
    this.threshold = 22,
    this.minimumChangedPixels = 12,
    this.minimumComponentPixels = 10,
  });

  final int threshold;
  final int minimumChangedPixels;
  final int minimumComponentPixels;

  MotionSample? detect(MotionFrame previous, MotionFrame current) {
    if (!_validPair(previous, current)) return null;
    final mask = _difference(previous, current);
    if (mask.changed < minimumChangedPixels) return null;
    final regions = ConnectedMotionRegions(mask.values, current.gridWidth,
      current.gridHeight).scan(minimumPixels: minimumComponentPixels, maximumRegions: 1);
    if (regions == null || regions.isEmpty) return null;
    return _sample(regions.single, current, mask.changed);
  }

  bool _validPair(MotionFrame a, MotionFrame b) =>
      a.isValid && b.isValid && a.matches(b) &&
      threshold >= 0 && threshold <= 255 &&
      minimumChangedPixels > 0 && minimumComponentPixels > 0;

  _ChangedMask _difference(MotionFrame previous, MotionFrame current) {
    final result = _ChangedMask(current.values.length);
    for (var i = 0; i < result.values.length; i++) {
      if ((current.values[i] - previous.values[i]).abs() > threshold) {
        result.values[i] = 1;
        result.changed++;
      }
    }
    return result;
  }

  MotionSample _sample(ConnectedMotionRegion region, MotionFrame frame, int changed) {
    final divisor = math.max(1, frame.gridWidth - 1);
    return MotionSample(
      x: region.centreX / divisor,
      leftX: region.minX / divisor,
      rightX: region.maxX / divisor,
      coverage: changed / frame.values.length,
    );
  }
}

class _ChangedMask {
  _ChangedMask(int length) : values = Uint8List(length);
  final Uint8List values;
  int changed = 0;
}
