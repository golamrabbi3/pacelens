import 'preview_track.dart';
import 'video_timestamp_index.dart';

/// Bounded navigation suggestions, never decoded frames or observations.
class PreviewReviewQueue {
  PreviewReviewQueue._(this.track, this.index, Iterable<Duration> candidates,
      this.hasMore, Iterable<Duration> nativeConflicts)
      : candidates = List.unmodifiable(candidates),
        nativeConflicts = List.unmodifiable(nativeConflicts);

  static const pageSize = 8;
  final PreviewTrack track;
  final VideoTimestampIndex index;
  final List<Duration> candidates;
  final bool hasMore;

  /// Indexed window keys occupied by an annotation with a different (or
  /// missing) native PTS. Never open these as unreviewed candidates.
  final List<Duration> nativeConflicts;

  static PreviewReviewQueue? forWindow(PreviewTrack track, VideoTimestampIndex? index) {
    if (!track.window.isComplete || index == null ||
        index.nativeTimeAt(index.timestamps.first) == null) return null;
    final pending = _pending(track, index).take(pageSize + 1).toList();
    return PreviewReviewQueue._(
      track, index, pending.take(pageSize), pending.length > pageSize,
      _nativeConflicts(track, index),
    );
  }

  static List<Duration> _nativeConflicts(PreviewTrack track, VideoTimestampIndex index) {
    final frames = [
      ...track.windowPoints.map((point) => point.frameIdentity),
      ...track.windowGaps.map((gap) => gap.frameIdentity),
    ];
    return frames.where((frame) => index.contains(frame.timestamp) &&
        !index.matchesCandidate(frame.timestamp, frame.nativeTime))
        .map((frame) => frame.timestamp).toSet().toList()..sort();
  }

  static Iterable<Duration> _pending(PreviewTrack track, VideoTimestampIndex index) sync* {
    final occupied = {
      ...track.points.map((point) => point.timestamp),
      ...track.gaps.map((gap) => gap.timestamp),
    };
    final end = track.window.end!.timestamp;
    var time = index.nextAfter(track.window.start!.timestamp);
    while (time != null && time < end) {
      if (!occupied.contains(time)) yield time;
      time = index.nextAfter(time);
    }
  }

  bool canOpen(PreviewTrack current, VideoTimestampIndex? currentIndex, Duration time) =>
      identical(track, current) && identical(index, currentIndex) && candidates.contains(time);
}
