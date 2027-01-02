import 'preview_evidence_plan.dart';
import 'preview_frame_identity.dart';

/// Proposed archive membership, not evidence of successful frame retrieval.
/// The measurement recheck remains unchanged when extra pairs are selected.
class PreviewArchivePlan {
  PreviewArchivePlan._(this.evidence, Iterable<PreviewFrameIdentity> selected)
      : frames = List.unmodifiable(selected);

  static const maximumFrames = 64;
  final PreviewEvidencePlan evidence;
  final List<PreviewFrameIdentity> frames;

  Iterable<PreviewFrameIdentity> get additionalFrames =>
      frames.skip(evidence.frames.length);

  factory PreviewArchivePlan.select(PreviewEvidencePlan evidence, {
    bool includeAppearance = false,
    int limit = maximumFrames,
  }) {
    if (limit < evidence.frames.length || limit > maximumFrames) {
      throw ArgumentError.value(limit, 'limit', 'Invalid archive frame budget.');
    }
    final selected = {for (final frame in evidence.frames) frame.timestamp: frame};
    if (includeAppearance) _selectPairs(evidence, selected, limit);
    return PreviewArchivePlan._(evidence, selected.values);
  }

  static void _selectPairs(PreviewEvidencePlan evidence,
      Map<Duration, PreviewFrameIdentity> selected, int limit) {
    for (final point in evidence.track.windowPoints) {
      final review = point.appearanceReview;
      if (review == null || point.videoUri != evidence.metadata.uri) continue;
      final pair = [review.seedFrame, point.frameIdentity];
      if (!pair.every((frame) => _eligible(evidence, frame))) continue;
      _addPair(selected, pair, limit);
    }
  }

  static bool _eligible(PreviewEvidencePlan evidence, PreviewFrameIdentity frame) =>
      !frame.timestamp.isNegative && frame.timestamp < evidence.metadata.duration &&
      frame.nativeTime?.matchesRounded(frame.timestamp) == true &&
      frame.hasSameRaster(evidence.calibration.frameIdentity);

  static void _addPair(Map<Duration, PreviewFrameIdentity> selected,
      List<PreviewFrameIdentity> pair, int limit) {
    if (pair.any((frame) => selected.containsKey(frame.timestamp) &&
        selected[frame.timestamp] != frame)) return;
    final missing = pair.where((frame) => !selected.containsKey(frame.timestamp)).toList();
    if (selected.length + missing.length > limit) return;
    for (final frame in missing) {
      selected[frame.timestamp] = frame;
    }
  }
}
