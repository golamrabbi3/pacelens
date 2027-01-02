import 'manual_preview_point.dart';
import 'preview_track.dart';
import 'video_timestamp_index.dart';

/// Describes candidate-time equality only, not decoded frame availability.
class PreviewCandidateCoverage {
  const PreviewCandidateCoverage._({
    required this.candidates,
    required this.matchedAccepted,
    required this.nativeMatchedAccepted,
    required this.matchedNonAccepted,
    required this.matchedUnresolved,
    required this.conflictingCandidates,
    required this.unresolvedOutsideIndex,
    required this.acceptedOutsideIndex,
  });

  final int candidates;
  final int matchedAccepted;

  /// Accepted points with matching non-null rational presentation values.
  final int nativeMatchedAccepted;
  final int matchedNonAccepted;
  final int matchedUnresolved;

  /// Occupied rounded keys with incompatible native values, not openable gaps.
  final int conflictingCandidates;
  final int unresolvedOutsideIndex;
  final int acceptedOutsideIndex;

  int get unannotated => candidates - matchedAccepted - matchedNonAccepted -
      matchedUnresolved - conflictingCandidates;

  static PreviewCandidateCoverage _compare(
    VideoTimestampIndex index,
    PreviewTrack track,
    List<ManualPreviewPoint> points,
    int acceptedCount,
  ) {
    final matchedGaps = _matchedGapTimes(index, track.windowGaps);
    final matches = _matchedPoints(index, points, matchedGaps);
    final accepted = matches.where(_isAccepted).toList();
    return PreviewCandidateCoverage._(
      candidates: index.countBetween(track.window.start!.timestamp, track.window.end!.timestamp),
      matchedAccepted: accepted.length,
      nativeMatchedAccepted: accepted.where((point) => point.nativeTime != null).length,
      matchedNonAccepted: matches.length - accepted.length,
      matchedUnresolved: matchedGaps.length,
      conflictingCandidates: track.windowNativeConflicts(index).length,
      unresolvedOutsideIndex: track.windowGaps.length - matchedGaps.length,
      acceptedOutsideIndex: acceptedCount - accepted.length,
    );
  }

  static List<ManualPreviewPoint> _matchedPoints(
    VideoTimestampIndex index, List<ManualPreviewPoint> points, Set<Duration> matchedGaps,
  ) => points.where((point) => index.matchesCandidate(point.timestamp, point.nativeTime) &&
      !matchedGaps.contains(point.timestamp)).toList();

  static Set<Duration> _matchedGapTimes(VideoTimestampIndex index, Iterable<PreviewTrackGap> gaps) =>
      gaps.where((gap) => index.matchesCandidate(gap.timestamp, gap.frameIdentity.nativeTime))
          .map((gap) => gap.timestamp).toSet();
}

/// Current manual review coverage; no inferred observations or confidence.
class PreviewWindowDiagnostics {
  const PreviewWindowDiagnostics._({
    required this.span,
    required this.acceptedCount,
    required this.uncertainCount,
    required this.rejectedCount,
    required this.unresolvedCount,
    required this.longestAcceptedGap,
    required this.coverage,
  });

  final Duration span;
  final int acceptedCount;
  final int uncertainCount;
  final int rejectedCount;
  final int unresolvedCount;
  final Duration longestAcceptedGap;
  final PreviewCandidateCoverage? coverage;

  static PreviewWindowDiagnostics? inspect(
    PreviewTrack track, {
    VideoTimestampIndex? index,
  }) {
    final window = track.window;
    if (!window.isComplete) return null;
    final points = track.windowPoints.toList();
    return _summarize(track, points, index);
  }

  static PreviewWindowDiagnostics _summarize(
    PreviewTrack track,
    List<ManualPreviewPoint> points,
    VideoTimestampIndex? index,
  ) {
    final accepted = points.where(_isAccepted).toList();
    return PreviewWindowDiagnostics._(
      span: track.window.elapsed!,
      acceptedCount: accepted.length,
      uncertainCount: _count(points, PreviewPointStatus.uncertain),
      rejectedCount: _count(points, PreviewPointStatus.rejected),
      unresolvedCount: track.windowGaps.length,
      longestAcceptedGap: _longestGap(accepted),
      coverage: index == null ? null : PreviewCandidateCoverage._compare(
        index, track, points, accepted.length,
      ),
    );
  }

  static int _count(List<ManualPreviewPoint> points, PreviewPointStatus status) =>
      points.where((point) => point.status == status).length;

  static Duration _longestGap(List<ManualPreviewPoint> accepted) {
    var longest = Duration.zero;
    for (var i = 1; i < accepted.length; i++) {
      final gap = accepted[i].timestamp - accepted[i - 1].timestamp;
      if (gap > longest) longest = gap;
    }
    return longest;
  }
}

bool _isAccepted(ManualPreviewPoint point) =>
    point.status == PreviewPointStatus.accepted;
