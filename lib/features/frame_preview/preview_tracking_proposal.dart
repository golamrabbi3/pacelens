import 'dart:ui';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';

/// Review-only position tied to the exact seed and target image.
class PreviewTrackingProposal {
  const PreviewTrackingProposal({
    required this.seed,
    required this.target,
    required this.point,
  });

  final ManualPreviewPoint seed;
  final PreviewFrameIdentity target;
  final Offset point;

  bool isCurrent(PreviewTrack track, PreviewFrameIdentity? frame) =>
      frame == target &&
      identical(track.forFrame(seed.frameIdentity), seed) &&
      track.atTimestamp(target.timestamp) == null;
}
