import 'dart:typed_data';
import 'dart:ui';

import '../entities/preview_frame_identity.dart';
import '../entities/preview_luma_frame.dart';
import '../entities/video_timestamp_index.dart';
import 'connected_motion_regions.dart';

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
      index.hasBoundedNativeGap(a.timestamp, b.timestamp, maximumGap) &&
      index.hasBoundedNativeGap(b.timestamp, c.timestamp, maximumGap);

  bool _indexed(PreviewFrameIdentity frame, VideoTimestampIndex index) =>
      frame.nativeTime != null &&
      frame.nativeTime!.matchesRounded(frame.timestamp) &&
      index.matchesCandidate(frame.timestamp, frame.nativeTime);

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
    final scanner = ConnectedMotionRegions(mask.values, frame.width, frame.height);
    final components = scanner.scan(minimumPixels: minimumRegionPixels, maximumRegions: maximumRegions);
    final regions = components?.map(_previewRegion).toList();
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

PreviewMotionRegion _previewRegion(ConnectedMotionRegion region) => PreviewMotionRegion(
  Offset(region.centreX + 0.5, region.centreY + 0.5),
  Rect.fromLTRB(region.minX.toDouble(), region.minY.toDouble(),
    region.maxX.toDouble() + 1, region.maxY.toDouble() + 1),
  region.count,
);
