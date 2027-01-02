import 'manual_preview_point.dart';
import 'preview_frame_identity.dart';
import 'video_timestamp_index.dart';

enum PreviewTrackWriteStatus {
  saved,
  staleSession,
  calibrationRequired,
  incompatibleRaster,
  timestampConflict,
  capacityReached,
}

enum MeasurementBoundary { start, end }

/// User-selected measurement bounds, not an inferred release or impact time.
class PreviewMeasurementWindow {
  const PreviewMeasurementWindow.empty() : start = null, end = null;
  const PreviewMeasurementWindow._(this.start, this.end);

  final PreviewFrameIdentity? start;
  final PreviewFrameIdentity? end;

  bool get isEmpty => start == null && end == null;
  bool get isComplete => start != null && end != null;

  Duration? get elapsed =>
      isComplete ? end!.timestamp - start!.timestamp : null;

  bool contains(Duration timestamp) =>
      isComplete && timestamp >= start!.timestamp && timestamp <= end!.timestamp;
}

/// A user-confirmed unresolved sample, with no guessed object coordinate.
class PreviewTrackGap {
  const PreviewTrackGap(this.videoUri, this.frameIdentity);
  final Uri videoUri;
  final PreviewFrameIdentity frameIdentity;
  Duration get timestamp => frameIdentity.timestamp;
}

/// Session-only, sorted review metadata. No image bytes or guessed frame index.
class PreviewTrack {
  const PreviewTrack.empty()
    : points = const [],
      gaps = const [],
      window = const PreviewMeasurementWindow.empty();
  PreviewTrack._(Iterable<ManualPreviewPoint> points,
      Iterable<PreviewTrackGap> gaps, this.window)
    : points = List.unmodifiable(points),
      gaps = List.unmodifiable(gaps);

  static const maxPoints = 1000;
  final List<ManualPreviewPoint> points;
  final List<PreviewTrackGap> gaps;
  final PreviewMeasurementWindow window;

  PreviewFrameIdentity? get _firstFrame =>
      points.isNotEmpty ? points.first.frameIdentity : (gaps.isEmpty ? null : gaps.first.frameIdentity);
  Uri? get _videoUri => points.isNotEmpty ? points.first.videoUri : (gaps.isEmpty ? null : gaps.first.videoUri);

  bool acceptsRaster(PreviewFrameIdentity frame) =>
      _firstFrame?.hasSameRaster(frame) ?? true;

  PreviewTrackGap? gapAtTimestamp(Duration timestamp) {
    for (final gap in gaps) {
      if (gap.timestamp == timestamp) return gap;
    }
    return null;
  }

  PreviewTrackGap? gapForFrame(PreviewFrameIdentity frame) {
    final gap = gapAtTimestamp(frame.timestamp);
    return gap?.frameIdentity == frame ? gap : null;
  }

  Iterable<PreviewTrackGap> get windowGaps => gaps.where((gap) => window.contains(gap.timestamp));

  bool get hasWindowGaps => windowGaps.isNotEmpty;

  ManualPreviewPoint? atTimestamp(Duration timestamp) {
    for (final point in points) {
      if (point.timestamp == timestamp) return point;
    }
    return null;
  }

  ManualPreviewPoint? forFrame(PreviewFrameIdentity frame) {
    final point = atTimestamp(frame.timestamp);
    return point?.frameIdentity == frame ? point : null;
  }

  bool conflicts(PreviewFrameIdentity frame) =>
      (atTimestamp(frame.timestamp) != null && forFrame(frame) == null) ||
      (gapAtTimestamp(frame.timestamp) != null && gapForFrame(frame) == null);

  PreviewTrackWriteStatus _validateFrame(Uri uri, PreviewFrameIdentity frame) {
    if (_videoUri != null && _videoUri != uri) return PreviewTrackWriteStatus.staleSession;
    if (!acceptsRaster(frame)) return PreviewTrackWriteStatus.incompatibleRaster;
    if (conflicts(frame)) return PreviewTrackWriteStatus.timestampConflict;
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrackWriteStatus validate(ManualPreviewPoint point) {
    final status = _validateFrame(point.videoUri, point.frameIdentity);
    if (status != PreviewTrackWriteStatus.saved) return status;
    final replacesGap = point.status == PreviewPointStatus.accepted && gapForFrame(point.frameIdentity) != null;
    if (points.length + gaps.length >= maxPoints && forFrame(point.frameIdentity) == null && !replacesGap) {
      return PreviewTrackWriteStatus.capacityReached;
    }
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrackWriteStatus validateGap(PreviewTrackGap gap) {
    if (gap.videoUri.scheme != 'file' || gap.timestamp.isNegative ||
        gap.frameIdentity.nativeTime?.matchesRounded(gap.timestamp) != true) {
      return PreviewTrackWriteStatus.staleSession;
    }
    final status = _validateFrame(gap.videoUri, gap.frameIdentity);
    if (status != PreviewTrackWriteStatus.saved) return status;
    if (atTimestamp(gap.timestamp) != null) return PreviewTrackWriteStatus.timestampConflict;
    if (points.length + gaps.length >= maxPoints && gapForFrame(gap.frameIdentity) == null) {
      return PreviewTrackWriteStatus.capacityReached;
    }
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrack markGap(PreviewTrackGap gap) {
    if (validateGap(gap) != PreviewTrackWriteStatus.saved) throw StateError('Invalid review gap.');
    final updated = [...gaps.where((current) => current.timestamp != gap.timestamp), gap]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return PreviewTrack._(points, updated, window);
  }

  /// Explicit recovery of an unresolved marker at an indexed rounded-key
  /// collision. No saved coordinate may be replaced by this operation.
  bool canRebindGap(PreviewTrackGap expected, PreviewFrameIdentity replacement,
      VideoTimestampIndex index) =>
      identical(gapAtTimestamp(replacement.timestamp), expected) &&
      atTimestamp(replacement.timestamp) == null &&
      expected.frameIdentity.hasSameRaster(replacement) &&
      replacement.nativeTime != null &&
      index.matchesCandidate(replacement.timestamp, replacement.nativeTime) &&
      !index.matchesCandidate(expected.timestamp, expected.frameIdentity.nativeTime);

  PreviewTrack rebindGap(PreviewTrackGap expected, PreviewFrameIdentity replacement,
      VideoTimestampIndex index) {
    if (!canRebindGap(expected, replacement, index)) {
      throw StateError('Invalid unresolved sample recovery.');
    }
    final updated = gaps.map((gap) => identical(gap, expected)
        ? PreviewTrackGap(expected.videoUri, replacement) : gap);
    return PreviewTrack._(points, updated, window);
  }

  PreviewTrack upsert(ManualPreviewPoint point) {
    if (validate(point) != PreviewTrackWriteStatus.saved) {
      throw StateError('Invalid preview point update.');
    }
    final updated = [
      ...points.where((current) => current.timestamp != point.timestamp),
      point,
    ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final remaining = point.status == PreviewPointStatus.accepted
        ? gaps.where((gap) => gap.frameIdentity != point.frameIdentity) : gaps;
    return _withPoints(updated, remaining);
  }

  PreviewTrack remove(PreviewFrameIdentity frame) =>
      _withPoints(points.where((point) => point.frameIdentity != frame), gaps);

  bool isAcceptedFrame(PreviewFrameIdentity frame) =>
      forFrame(frame)?.status == PreviewPointStatus.accepted;

  bool canSelectBoundary(PreviewFrameIdentity frame, MeasurementBoundary boundary) {
    if (!isAcceptedFrame(frame)) return false;
    return switch (boundary) {
      MeasurementBoundary.start => window.end == null ||
          frame.timestamp < window.end!.timestamp,
      MeasurementBoundary.end => window.start == null ||
          frame.timestamp > window.start!.timestamp,
    };
  }

  PreviewTrack selectBoundary(PreviewFrameIdentity frame, MeasurementBoundary boundary) {
    if (!canSelectBoundary(frame, boundary)) {
      throw ArgumentError.value(frame, 'frame', 'Choose an accepted, ordered boundary.');
    }
    final selected = switch (boundary) {
      MeasurementBoundary.start => PreviewMeasurementWindow._(frame, window.end),
      MeasurementBoundary.end => PreviewMeasurementWindow._(window.start, frame),
    };
    return PreviewTrack._(points, gaps, selected);
  }

  PreviewTrack clearWindow() =>
      PreviewTrack._(points, gaps, const PreviewMeasurementWindow.empty());

  /// An endpoint demotion/deletion clears the range; it is never moved silently.
  PreviewTrack _withPoints(Iterable<ManualPreviewPoint> updated, Iterable<PreviewTrackGap> remaining) {
    final next = PreviewTrack._(updated, remaining, window);
    if (window.start != null && !next.isAcceptedFrame(window.start!)) {
      return next.clearWindow();
    }
    if (window.end != null && !next.isAcceptedFrame(window.end!)) {
      return next.clearWindow();
    }
    return next;
  }

  Iterable<ManualPreviewPoint> get windowPoints =>
      points.where((point) => window.contains(point.timestamp));

  /// Indexed keys occupied by a review with a different native time.
  /// A point and unresolved marker at the same key count only once.
  List<Duration> windowNativeConflicts(VideoTimestampIndex index) {
    final frames = [
      ...windowPoints.map((point) => point.frameIdentity),
      ...windowGaps.map((gap) => gap.frameIdentity),
    ];
    return frames.where((frame) => index.contains(frame.timestamp) &&
        !index.matchesCandidate(frame.timestamp, frame.nativeTime))
        .map((frame) => frame.timestamp).toSet().toList()..sort();
  }

  Iterable<ManualPreviewPoint> get windowAcceptedPoints =>
      windowPoints.where((point) => point.status == PreviewPointStatus.accepted);
}
