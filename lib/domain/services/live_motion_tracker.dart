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
      gridWidth - 1 <= (width - 1) ~/ step &&
      gridHeight - 1 <= (height - 1) ~/ step &&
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

enum MotionFrameStatus {
  awaitingPair, invalidFrame, discontinuous, noMotion, ambiguous, detected,
}

/// A missing candidate has no centroid. Coverage is present only when measured
/// from a valid frame pair, never inferred from an unavailable plane.
class MotionFrameResult {
  const MotionFrameResult._(this.status, {this.sample, this.coverage});
  const MotionFrameResult.awaitingPair() : this._(MotionFrameStatus.awaitingPair);
  const MotionFrameResult.invalidFrame() : this._(MotionFrameStatus.invalidFrame);
  const MotionFrameResult.discontinuous() : this._(MotionFrameStatus.discontinuous);
  const MotionFrameResult.noMotion([double? coverage])
      : this._(MotionFrameStatus.noMotion, coverage: coverage);
  const MotionFrameResult.ambiguous(double coverage)
      : this._(MotionFrameStatus.ambiguous, coverage: coverage);
  MotionFrameResult.detected(MotionSample sample)
      : this._(MotionFrameStatus.detected, sample: sample, coverage: sample.coverage);

  final MotionFrameStatus status;
  final MotionSample? sample;
  final double? coverage;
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

  MotionSample? detect(MotionFrame previous, MotionFrame current) =>
      diagnose(previous, current).sample;

  MotionFrameResult diagnose(MotionFrame previous, MotionFrame current) {
    if (!_validPair(previous, current)) return const MotionFrameResult.invalidFrame();
    final mask = _difference(previous, current);
    final coverage = mask.changed / current.values.length;
    if (mask.changed < minimumChangedPixels) return MotionFrameResult.noMotion(coverage);
    final regions = ConnectedMotionRegions(mask.values, current.gridWidth,
      current.gridHeight).scan(minimumPixels: minimumComponentPixels, maximumRegions: 1);
    if (regions == null) return MotionFrameResult.ambiguous(coverage);
    if (regions.isEmpty) return MotionFrameResult.noMotion(coverage);
    return MotionFrameResult.detected(_sample(regions.single, current, mask.changed));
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
    // Grid index zero represents source pixel zero, not a stretched grid.
    final divisor = math.max(1, frame.width - 1);
    return MotionSample(
      x: region.centreX * frame.step / divisor,
      leftX: region.minX * frame.step / divisor,
      rightX: region.maxX * frame.step / divisor,
      coverage: changed / frame.values.length,
    );
  }
}

class _ChangedMask {
  _ChangedMask(int length) : values = Uint8List(length);
  final Uint8List values;
  int changed = 0;
}
