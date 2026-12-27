import 'package:flutter/foundation.dart';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_luma_frame.dart';
import '../../domain/entities/video_timestamp_index.dart';
import '../../domain/services/preview_motion_candidates.dart';
import '../../domain/services/preview_scene_comparison.dart';
import '../../domain/services/preview_template_tracker.dart';

typedef _MatchInput = (PreviewTemplateSeed, PreviewLumaFrame, PreviewLumaFrame, Uri);
typedef _PriorInput = (PreviewLumaFrame, ManualPreviewPoint, PreviewLumaFrame, ManualPreviewPoint);
typedef _SceneInput = (PreviewSceneComparison, PreviewLumaFrame);
typedef _MotionInput = (PreviewLumaFrame, PreviewLumaFrame, PreviewLumaFrame, VideoTimestampIndex);

/// Only bounded luma, metadata and small scene accumulators cross the boundary.
/// Native decoding, image ownership and annotation state remain on the UI isolate.
class PreviewTrackingWorker {
  const PreviewTrackingWorker();

  Future<PreviewTemplateMatch> match(
    PreviewTemplateSeed seed, PreviewLumaFrame previous, PreviewLumaFrame target, Uri videoUri,
  ) => compute(_match, (seed, previous, target, videoUri), debugLabel: 'preview-match');

  Future<bool> agreesWithPrior(
    PreviewLumaFrame previous, ManualPreviewPoint prior,
    PreviewLumaFrame current, ManualPreviewPoint reviewed,
  ) => compute(_prior, (previous, prior, current, reviewed), debugLabel: 'preview-prior');

  Future<PreviewMotionResult> detectMotion(
    PreviewLumaFrame previous, PreviewLumaFrame middle, PreviewLumaFrame next,
    VideoTimestampIndex index,
  ) => compute(_motion, (previous, middle, next, index), debugLabel: 'preview-motion');

  /// One scene state is handed to a single bounded job at a time. On native
  /// targets compute copies it; the caller replaces its snapshot on return.
  Future<PreviewSceneComparison> compareScene(
    PreviewSceneComparison scene, PreviewLumaFrame frame,
  ) => compute(_scene, (scene, frame), debugLabel: 'preview-scene');

  static PreviewSceneComparison _scene(_SceneInput input) =>
      input.$1..add(input.$2);

  static PreviewTemplateMatch _match(_MatchInput input) =>
      const PreviewTemplateTracker().suggestVerified(input.$1, input.$2, input.$3, input.$4);

  static bool _prior(_PriorInput input) =>
      const PreviewTemplateTracker().agreesWithReviewedPoint(input.$1, input.$2, input.$3, input.$4);

  static PreviewMotionResult _motion(_MotionInput input) =>
      const PreviewMotionCandidates().detect(
        previous: input.$1, middle: input.$2, next: input.$3, index: input.$4,
      );
}
