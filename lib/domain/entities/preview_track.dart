import 'dart:ui';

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

/// Session-only, sorted point metadata. No image bytes or guessed frame index.
class PreviewTrack {
  const PreviewTrack.empty() : points = const [];
  PreviewTrack._(Iterable<ManualPreviewPoint> points)
    : points = List.unmodifiable(points);

  static const maxPoints = 1000;
  final List<ManualPreviewPoint> points;

  bool acceptsRaster(Size size) =>
      points.isEmpty || points.first.frameIdentity.size == size;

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
    if (!acceptsRaster(point.frameIdentity.size)) {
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
    return PreviewTrack._(updated);
  }

  PreviewTrack remove(PreviewFrameIdentity frame) =>
      PreviewTrack._(points.where((point) => point.frameIdentity != frame));
}
