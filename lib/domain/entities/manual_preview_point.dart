import 'dart:ui';

import 'native_presentation_time.dart';
import 'preview_appearance_review.dart';
import 'preview_frame_identity.dart';
import 'selected_video_frame.dart';
import 'timed_image_point.dart';
import 'video_frame.dart';

/// A human review decision, not a numeric tracker confidence.
enum PreviewPointStatus { accepted, uncertain, rejected }

/// A point explicitly placed on actual preview imagery. No frame index,
/// physical speed or inferred confidence is attached.
class ManualPreviewPoint implements NativeTimedImagePoint {
  const ManualPreviewPoint._(
    this.videoUri,
    this.frameIdentity,
    this.imagePoint,
    this.status, {
    this.appearanceReview,
  });

  final Uri videoUri;
  final PreviewFrameIdentity frameIdentity;
  @override
  final Offset imagePoint;
  final PreviewPointStatus status;
  final PreviewAppearanceReview? appearanceReview;

  @override
  Duration get timestamp => frameIdentity.timestamp;

  @override
  NativePresentationTime? get nativeTime => frameIdentity.nativeTime;

  factory ManualPreviewPoint.create({
    required VideoMetadata metadata,
    required SelectedVideoFrame frame,
    required Offset imagePoint,
    required PreviewPointStatus status,
  }) {
    if (metadata.uri.scheme != 'file' || frame.timestamp >= metadata.duration) {
      throw const FormatException('Point is outside an imported video session.');
    }
    if (!_inside(imagePoint, frame)) {
      throw const FormatException('Point is outside the decoded preview.');
    }
    return ManualPreviewPoint._(metadata.uri, frame.identity, imagePoint, status);
  }

  /// Attach only to a new explicit save from the exact current proposal.
  /// A later ordinary manual edit creates a fresh point without this snapshot.
  ManualPreviewPoint withAppearanceReview({
    required ManualPreviewPoint seed,
    required PreviewFrameIdentity target,
    required Offset proposedPoint,
    required PreviewReciprocalEvidence evidence,
  }) {
    if (!_canRecordAppearance(seed, target, proposedPoint, evidence)) {
      throw const FormatException('Proposal evidence does not match this review.');
    }
    final review = PreviewAppearanceReview(
      seedFrame: seed.frameIdentity, seedPoint: seed.imagePoint,
      proposedPoint: proposedPoint, evidence: evidence,
    );
    return ManualPreviewPoint._(videoUri, frameIdentity, imagePoint, status,
      appearanceReview: review);
  }

  bool _canRecordAppearance(ManualPreviewPoint seed, PreviewFrameIdentity target,
      Offset proposedPoint, PreviewReciprocalEvidence evidence) =>
      appearanceReview == null && frameIdentity == target &&
      seed.videoUri == videoUri && seed.status == PreviewPointStatus.accepted &&
      seed.timestamp < timestamp && seed.frameIdentity.hasSameRaster(target) &&
      _validAppearanceTiming(seed) &&
      proposedPoint.isFinite && (Offset.zero & target.size).contains(proposedPoint) &&
      evidence.isSuccessfulMatch;

  bool _validAppearanceTiming(ManualPreviewPoint seed) {
    final start = seed.nativeTime;
    final end = nativeTime;
    return start != null && end != null &&
        start.matchesRounded(seed.timestamp) && end.matchesRounded(timestamp) &&
        end.isWithinGapSince(start, PreviewReciprocalEvidence.maximumGap);
  }

  static bool _inside(Offset point, SelectedVideoFrame frame) =>
      point.dx.isFinite &&
      point.dy.isFinite &&
      point.dx >= 0 &&
      point.dy >= 0 &&
      point.dx < frame.width &&
      point.dy < frame.height;
}
