import 'manual_preview_point.dart';
import 'preview_frame_identity.dart';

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

/// Session-only, sorted point metadata. No image bytes or guessed frame index.
class PreviewTrack {
  const PreviewTrack.empty()
    : points = const [],
      window = const PreviewMeasurementWindow.empty();
  PreviewTrack._(Iterable<ManualPreviewPoint> points, this.window)
    : points = List.unmodifiable(points);

  static const maxPoints = 1000;
  final List<ManualPreviewPoint> points;
  final PreviewMeasurementWindow window;

  bool acceptsRaster(PreviewFrameIdentity frame) =>
      points.isEmpty || points.first.frameIdentity.hasSameRaster(frame);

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
      atTimestamp(frame.timestamp) != null && forFrame(frame) == null;

  PreviewTrackWriteStatus validate(ManualPreviewPoint point) {
    if (points.isNotEmpty && points.first.videoUri != point.videoUri) {
      return PreviewTrackWriteStatus.staleSession;
    }
    if (!acceptsRaster(point.frameIdentity)) {
      return PreviewTrackWriteStatus.incompatibleRaster;
    }
    if (conflicts(point.frameIdentity)) {
      return PreviewTrackWriteStatus.timestampConflict;
    }
    if (points.length >= maxPoints && forFrame(point.frameIdentity) == null) {
      return PreviewTrackWriteStatus.capacityReached;
    }
    return PreviewTrackWriteStatus.saved;
  }

  PreviewTrack upsert(ManualPreviewPoint point) {
    if (validate(point) != PreviewTrackWriteStatus.saved) {
      throw StateError('Invalid preview point update.');
    }
    final updated = [
      ...points.where((current) => current.timestamp != point.timestamp),
      point,
    ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return _withPoints(updated);
  }

  PreviewTrack remove(PreviewFrameIdentity frame) =>
      _withPoints(points.where((point) => point.frameIdentity != frame));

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
    return PreviewTrack._(points, selected);
  }

  PreviewTrack clearWindow() =>
      PreviewTrack._(points, const PreviewMeasurementWindow.empty());

  /// An endpoint demotion/deletion clears the range; it is never moved silently.
  PreviewTrack _withPoints(Iterable<ManualPreviewPoint> updated) {
    final next = PreviewTrack._(updated, window);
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

  Iterable<ManualPreviewPoint> get windowAcceptedPoints =>
      windowPoints.where((point) => point.status == PreviewPointStatus.accepted);
}
