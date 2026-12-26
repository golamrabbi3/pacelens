import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../entities/preview_frame_identity.dart';
import '../entities/preview_luma_frame.dart';
import '../entities/video_timestamp_index.dart';

enum PreviewMotionStatus { candidates, noMotion, sceneChange, incompatible, tooManyCandidates }

/// A changed region in the middle preview, not a classified object or track.
class PreviewMotionRegion {
  const PreviewMotionRegion(this.centre, this.bounds, this.changedPixels);

  final Offset centre;
  final Rect bounds;
  final int changedPixels;
}

class PreviewMotionResult {
  const PreviewMotionResult._(this.status, this.frame, {
    this.regions = const [],
    this.previousChangeFraction,
    this.nextChangeFraction,
  });

  final PreviewMotionStatus status;
  final PreviewFrameIdentity frame;
  final List<PreviewMotionRegion> regions;
  final double? previousChangeFraction;
  final double? nextChangeFraction;
}

/// Three-frame local motion proposals. The caller must supply actual previews
/// from the same checked local source; candidate times are not sensor times.
/// Difference intersection reduces two-frame ghosting, but cannot prove identity.
class PreviewMotionCandidates {
  const PreviewMotionCandidates();

  static const maximumGap = Duration(milliseconds: 100);
  static const threshold = 24;
  static const minimumRegionPixels = 6;
  static const maximumRegions = 12;
  static const maximumSceneChange = 0.25;

  PreviewMotionResult detect({
    required PreviewLumaFrame previous,
    required PreviewLumaFrame middle,
    required PreviewLumaFrame next,
    required VideoTimestampIndex index,
  }) {
    if (!_compatible(previous.identity, middle.identity, next.identity, index)) {
      return PreviewMotionResult._(PreviewMotionStatus.incompatible, middle.identity);
    }
    final mask = _difference(previous, middle, next);
    return _regions(mask, middle.identity);
  }

  bool _compatible(PreviewFrameIdentity a, PreviewFrameIdentity b,
      PreviewFrameIdentity c, VideoTimestampIndex index) =>
      a.hasSameRaster(b) && b.hasSameRaster(c) &&
      _indexed(a, index) && _indexed(b, index) && _indexed(c, index) &&
      index.nextAfter(a.timestamp) == b.timestamp &&
      index.nextAfter(b.timestamp) == c.timestamp &&
      _validGap(a, b) && _validGap(b, c);

  bool _indexed(PreviewFrameIdentity frame, VideoTimestampIndex index) =>
      frame.nativeTime != null &&
      frame.nativeTime!.matchesRounded(frame.timestamp) &&
      index.matchesCandidate(frame.timestamp, frame.nativeTime);

  bool _validGap(PreviewFrameIdentity a, PreviewFrameIdentity b) {
    final seconds = b.nativeTime!.secondsSince(a.nativeTime!);
    return seconds.isFinite && seconds > 0 &&
        seconds <= maximumGap.inMicroseconds / Duration.microsecondsPerSecond;
  }

  _MotionMask _difference(PreviewLumaFrame a, PreviewLumaFrame b, PreviewLumaFrame c) {
    final result = _MotionMask(b.width * b.height);
    for (var i = 0; i < result.values.length; i++) {
      final x = i % b.width;
      final y = i ~/ b.width;
      result.observe(i, b.at(x, y) - a.at(x, y), b.at(x, y) - c.at(x, y));
    }
    return result;
  }

  PreviewMotionResult _regions(_MotionMask mask, PreviewFrameIdentity frame) {
    if (mask.previousFraction > maximumSceneChange || mask.nextFraction > maximumSceneChange) {
      return mask.report(PreviewMotionStatus.sceneChange, frame);
    }
    final scanner = _RegionScanner(mask.values, frame.width, frame.height);
    final regions = scanner.scan();
    if (regions == null) return mask.report(PreviewMotionStatus.tooManyCandidates, frame);
    return mask.report(regions.isEmpty ? PreviewMotionStatus.noMotion : PreviewMotionStatus.candidates,
      frame, regions);
  }
}

class _MotionMask {
  _MotionMask(int count) : values = Uint8List(count);
  final Uint8List values;
  int _previousChanged = 0;
  int _nextChanged = 0;

  double get previousFraction => _previousChanged / values.length;
  double get nextFraction => _nextChanged / values.length;

  void observe(int index, int previousDelta, int nextDelta) {
    if (previousDelta.abs() >= PreviewMotionCandidates.threshold) _previousChanged++;
    if (nextDelta.abs() >= PreviewMotionCandidates.threshold) _nextChanged++;
    final samePolarity = (previousDelta > 0) == (nextDelta > 0);
    if (samePolarity && previousDelta.abs() >= PreviewMotionCandidates.threshold &&
        nextDelta.abs() >= PreviewMotionCandidates.threshold) {
      values[index] = 1;
    }
  }

  PreviewMotionResult report(PreviewMotionStatus status, PreviewFrameIdentity frame,
      [List<PreviewMotionRegion> regions = const []]) => PreviewMotionResult._(
    status, frame, regions: List.unmodifiable(regions),
    previousChangeFraction: previousFraction, nextChangeFraction: nextFraction,
  );
}

/// Destructive walk of an owned mask; each pixel enters a bounded queue at most once.
class _RegionScanner {
  _RegionScanner(this.mask, this.width, this.height) : _queue = Int32List(mask.length);

  final Uint8List mask;
  final int width;
  final int height;
  final Int32List _queue;
  int _tail = 0;

  List<PreviewMotionRegion>? scan() {
    final regions = <PreviewMotionRegion>[];
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] == 0) continue;
      final region = _component(i);
      if (region.changedPixels < PreviewMotionCandidates.minimumRegionPixels) continue;
      if (regions.length == PreviewMotionCandidates.maximumRegions) return null;
      regions.add(region);
    }
    return regions;
  }

  PreviewMotionRegion _component(int start) {
    _tail = 0;
    _enqueue(start);
    final builder = _RegionBuilder(width, height);
    for (var head = 0; head < _tail; head++) {
      final point = _queue[head];
      final x = point % width;
      final y = point ~/ width;
      builder.add(x, y);
      _neighbors(x, y);
    }
    return builder.build();
  }

  void _neighbors(int x, int y) {
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final nx = x + dx;
        final ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
        _enqueue(ny * width + nx);
      }
    }
  }

  void _enqueue(int index) {
    if (mask[index] == 0) return;
    mask[index] = 0;
    _queue[_tail++] = index;
  }
}

class _RegionBuilder {
  _RegionBuilder(this.minX, this.minY);
  int minX, minY;
  int maxX = -1, maxY = -1;
  int count = 0, sumX = 0, sumY = 0;

  void add(int x, int y) {
    minX = math.min(minX, x);
    minY = math.min(minY, y);
    maxX = math.max(maxX, x);
    maxY = math.max(maxY, y);
    sumX += x;
    sumY += y;
    count++;
  }

  PreviewMotionRegion build() => PreviewMotionRegion(
    Offset(sumX / count + 0.5, sumY / count + 0.5),
    Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX.toDouble() + 1, maxY.toDouble() + 1),
    count,
  );
}
