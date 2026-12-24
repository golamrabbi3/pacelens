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
    required this.acceptedOutsideIndex,
  });

  final int candidates;
  final int matchedAccepted;

  /// Accepted points with matching non-null rational presentation values.
  final int nativeMatchedAccepted;
  final int matchedNonAccepted;
  final int acceptedOutsideIndex;

  int get unannotated => candidates - matchedAccepted - matchedNonAccepted;

  static PreviewCandidateCoverage _compare(
    VideoTimestampIndex index,
    PreviewMeasurementWindow window,
    List<ManualPreviewPoint> points,
    int acceptedCount,
  ) {
    final matches = points.where((point) =>
      index.matchesCandidate(point.timestamp, point.nativeTime),
    ).toList();
    final accepted = matches.where(_isAccepted).toList();
    return PreviewCandidateCoverage._(
      candidates: index.countBetween(window.start!.timestamp, window.end!.timestamp),
      matchedAccepted: accepted.length,
      nativeMatchedAccepted: accepted.where((point) => point.nativeTime != null).length,
      matchedNonAccepted: matches.length - accepted.length,
      acceptedOutsideIndex: acceptedCount - accepted.length,
    );
  }
}

/// Current manual review coverage; no inferred observations or confidence.
class PreviewWindowDiagnostics {
  const PreviewWindowDiagnostics._({
    required this.span,
    required this.acceptedCount,
    required this.uncertainCount,
    required this.rejectedCount,
    required this.longestAcceptedGap,
    required this.coverage,
  });

  final Duration span;
  final int acceptedCount;
  final int uncertainCount;
  final int rejectedCount;
  final Duration longestAcceptedGap;
  final PreviewCandidateCoverage? coverage;

  static PreviewWindowDiagnostics? inspect(
    PreviewTrack track, {
    VideoTimestampIndex? index,
  }) {
    final window = track.window;
    if (!window.isComplete) return null;
    final points = track.windowPoints.toList();
    return _summarize(window, points, index);
  }

  static PreviewWindowDiagnostics _summarize(
    PreviewMeasurementWindow window,
    List<ManualPreviewPoint> points,
    VideoTimestampIndex? index,
  ) {
    final accepted = points.where(_isAccepted).toList();
    return PreviewWindowDiagnostics._(
      span: window.elapsed!,
      acceptedCount: accepted.length,
      uncertainCount: _count(points, PreviewPointStatus.uncertain),
      rejectedCount: _count(points, PreviewPointStatus.rejected),
      longestAcceptedGap: _longestGap(accepted),
      coverage: index == null ? null : PreviewCandidateCoverage._compare(
        index, window, points, accepted.length,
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
