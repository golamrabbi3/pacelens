import 'dart:ui';

import '../entities/manual_preview_point.dart';
import '../entities/preview_frame_identity.dart';
import '../entities/preview_track.dart';
import '../entities/video_timestamp_index.dart';
import 'preview_template_tracker.dart';

enum PreviewContinuityStatus { appearanceOnly, consistent, unavailable, inconsistent }

/// Diagnostic veto on an existing appearance match; never an observed point,
/// calibrated motion estimate or probability of object identity.
class PreviewContinuityCheck {
  const PreviewContinuityCheck._(this.status, {
    this.predicted, this.residualPixels, this.tolerancePixels,
  });

  final PreviewContinuityStatus status;
  final Offset? predicted;
  final double? residualPixels;
  final double? tolerancePixels;

  bool get allowsSuggestion => status == PreviewContinuityStatus.appearanceOnly ||
      status == PreviewContinuityStatus.consistent;
}

/// Uses only the immediately preceding accepted point and accepted seed.
/// The extrapolation is a conservative veto, not a replacement for appearance.
class PreviewContinuityGate {
  const PreviewContinuityGate();

  static const _unavailable = PreviewContinuityCheck._(PreviewContinuityStatus.unavailable);
  static const _appearanceOnly = PreviewContinuityCheck._(PreviewContinuityStatus.appearanceOnly);

  PreviewContinuityCheck check({
    required PreviewTrack track,
    required ManualPreviewPoint seed,
    required PreviewFrameIdentity target,
    required Offset matchedPoint,
    required VideoTimestampIndex index,
    required bool sourceChecked,
  }) {
    if (!_validTarget(track, seed, target, matchedPoint, index)) return _unavailable;
    if (hasUnresolvedPrior(track, seed, index)) return _unavailable;
    final prior = priorFor(track, seed, index);
    if (prior == null) return _appearanceOnly;
    if (!sourceChecked || !isEligiblePrior(prior, seed, index)) return _unavailable;
    final ratio = _intervalRatio(prior, seed, target);
    if (ratio == null) return _unavailable;
    return _compare(prior.imagePoint, seed.imagePoint, matchedPoint, ratio);
  }

  bool _validTarget(PreviewTrack track, ManualPreviewPoint seed,
      PreviewFrameIdentity target, Offset match, VideoTimestampIndex index) =>
      seed.status == PreviewPointStatus.accepted &&
      identical(track.forFrame(seed.frameIdentity), seed) &&
      track.atTimestamp(target.timestamp) == null &&
      track.gapAtTimestamp(target.timestamp) == null &&
      seed.frameIdentity.hasSameRaster(target) &&
      _indexed(seed.frameIdentity, index) && _indexed(target, index) &&
      index.nextAfter(seed.timestamp) == target.timestamp &&
      index.hasBoundedNativeGap(seed.timestamp, target.timestamp, PreviewTemplateTracker.maximumGap) &&
      match.isFinite && (Offset.zero & target.size).contains(match);

  /// An explicitly unresolved predecessor is not equivalent to no review.
  bool hasUnresolvedPrior(PreviewTrack track, ManualPreviewPoint seed, VideoTimestampIndex index) {
    final previousTime = index.previousBefore(seed.timestamp);
    return previousTime != null && track.gapAtTimestamp(previousTime) != null;
  }

  ManualPreviewPoint? priorFor(PreviewTrack track, ManualPreviewPoint seed, VideoTimestampIndex index) {
    final previousTime = index.previousBefore(seed.timestamp);
    return previousTime == null ? null : track.atTimestamp(previousTime);
  }

  bool isEligiblePrior(ManualPreviewPoint prior, ManualPreviewPoint seed, VideoTimestampIndex index) =>
      prior.status == PreviewPointStatus.accepted &&
      prior.videoUri == seed.videoUri &&
      prior.frameIdentity.hasSameRaster(seed.frameIdentity) &&
      _indexed(prior.frameIdentity, index) && _indexed(seed.frameIdentity, index) &&
      index.previousBefore(seed.timestamp) == prior.timestamp &&
      index.hasBoundedNativeGap(prior.timestamp, seed.timestamp, PreviewTemplateTracker.maximumGap);

  bool _indexed(PreviewFrameIdentity frame, VideoTimestampIndex index) =>
      frame.nativeTime != null && frame.nativeTime!.matchesRounded(frame.timestamp) &&
      index.matchesCandidate(frame.timestamp, frame.nativeTime);

  double? _intervalRatio(ManualPreviewPoint prior, ManualPreviewPoint seed, PreviewFrameIdentity target) {
    final earlier = seed.nativeTime!.secondsSince(prior.nativeTime!);
    final later = target.nativeTime!.secondsSince(seed.nativeTime!);
    final ratio = later / earlier;
    return ratio >= 0.5 && ratio <= 2 ? ratio : null;
  }

  PreviewContinuityCheck _compare(Offset prior, Offset seed, Offset match, double ratio) {
    final displacement = (seed - prior) * ratio;
    final predicted = seed + displacement;
    final residual = (match - predicted).distance;
    // Preview pixel heuristic: 3 px floor, up to 8 px for larger steps.
    final tolerance = (3 + displacement.distance * 0.25).clamp(3.0, 8.0).toDouble();
    final status = residual <= tolerance
        ? PreviewContinuityStatus.consistent : PreviewContinuityStatus.inconsistent;
    return PreviewContinuityCheck._(status,
      predicted: predicted, residualPixels: residual, tolerancePixels: tolerance);
  }
}
