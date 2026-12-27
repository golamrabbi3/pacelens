import 'preview_calibration.dart';
import 'preview_frame_identity.dart';
import 'preview_track.dart';
import 'video_frame.dart';

/// Immutable session snapshot: calibration plus every accepted window point.
class PreviewEvidencePlan {
  PreviewEvidencePlan._(this.metadata, this.calibration, this.track, this.frames);

  final VideoMetadata metadata;
  final PreviewCalibration calibration;
  final PreviewTrack track;
  final List<PreviewFrameIdentity> frames;

  factory PreviewEvidencePlan.create({
    required VideoMetadata metadata,
    required PreviewCalibration calibration,
    required PreviewTrack track,
  }) {
    if (!track.window.isComplete || calibration.videoUri != metadata.uri) {
      throw ArgumentError('Complete calibration and a measurement window first.');
    }
    if (track.hasWindowGaps) throw ArgumentError('Measurement window contains unresolved samples.');
    final identities = _identities(metadata, calibration, track);
    return PreviewEvidencePlan._(
      metadata, calibration, track, List.unmodifiable(identities.values),
    );
  }

  static Map<Duration, PreviewFrameIdentity> _identities(
    VideoMetadata metadata, PreviewCalibration calibration, PreviewTrack track,
  ) {
    final identities = <Duration, PreviewFrameIdentity>{};
    _add(identities, calibration.frameIdentity, metadata, calibration);
    for (final point in track.windowAcceptedPoints) {
      if (point.videoUri != metadata.uri) {
        throw ArgumentError('Evidence belongs to a different video.');
      }
      _add(identities, point.frameIdentity, metadata, calibration);
    }
    return identities;
  }

  static void _add(
    Map<Duration, PreviewFrameIdentity> identities, PreviewFrameIdentity frame,
    VideoMetadata metadata, PreviewCalibration calibration,
  ) {
    if (frame.timestamp.isNegative || frame.timestamp >= metadata.duration ||
        !frame.hasSameRaster(calibration.frameIdentity)) {
      throw ArgumentError('Evidence has incompatible time or geometry.');
    }
    final previous = identities[frame.timestamp];
    if (previous != null && previous != frame) {
      throw ArgumentError('Different imagery at one evidence timestamp.');
    }
    identities[frame.timestamp] = frame;
  }
}
