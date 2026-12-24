import '../entities/preview_evidence_plan.dart';
import '../entities/preview_frame_identity.dart';
import 'preview_scene_comparison.dart';

enum PreviewEvidenceStatus { matched, failed, interrupted }

class PreviewEvidenceResult {
  const PreviewEvidenceResult(this.status, this.checked, {this.failedFrame})
    : _matchedPlan = null, scene = null;

  PreviewEvidenceResult._matched(PreviewEvidencePlan plan, this.scene)
    : status = PreviewEvidenceStatus.matched,
      checked = plan.frames.length,
      failedFrame = null,
      _matchedPlan = plan;

  final PreviewEvidencePlan? _matchedPlan;

  /// Only a completed recheck of this exact immutable plan qualifies.
  bool matchesPlan(PreviewEvidencePlan plan) => identical(_matchedPlan, plan);

  final PreviewEvidenceStatus status;
  final int checked;
  final PreviewFrameIdentity? failedFrame;
  final PreviewSceneReport? scene;
}

/// Rechecks identities sequentially; never infers missing frames or confidence.
class PreviewEvidenceVerifier {
  const PreviewEvidenceVerifier();

  Future<PreviewEvidenceResult> verify(
    PreviewEvidencePlan plan, {
    required Future<bool> Function(PreviewFrameIdentity) check,
    required bool Function() shouldContinue,
    required void Function(int) onProgress,
    PreviewSceneReport Function()? sceneReport,
  }) async {
    var checked = 0;
    for (final frame in plan.frames) {
      if (!shouldContinue()) return _interrupted(checked);
      final matched = await check(frame);
      if (!shouldContinue()) return _interrupted(checked);
      if (!matched) {
        return PreviewEvidenceResult(PreviewEvidenceStatus.failed, checked, failedFrame: frame);
      }
      onProgress(++checked);
    }
    return shouldContinue()
        ? PreviewEvidenceResult._matched(plan, sceneReport?.call())
        : _interrupted(checked);
  }

  PreviewEvidenceResult _interrupted(int checked) =>
      PreviewEvidenceResult(PreviewEvidenceStatus.interrupted, checked);
}
