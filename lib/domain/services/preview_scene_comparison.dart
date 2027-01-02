import '../entities/preview_frame_identity.dart';
import '../entities/preview_luma_frame.dart';
import 'preview_scene_patch.dart';
import 'preview_scene_translation.dart';

enum PreviewSceneStatus { unavailable, insufficientTexture, compared }

/// Appearance and coherent preview offset diagnostics, not camera motion.
class PreviewSceneReport {
  const PreviewSceneReport._(
    this.status, this.referencePatchCount, this.comparedFrames,
    this.maximumChangedPatches, this.worstTime, [this.offsets]
  );

  final PreviewSceneStatus status;
  final int referencePatchCount;
  final int comparedFrames;
  final int? maximumChangedPatches;
  final Duration? worstTime;
  final PreviewSceneOffsetSummary? offsets;
}

/// Calibration-reference comparison. Retains at most 16 small patches,
/// never a reference image or a per-frame history.
class PreviewSceneComparison {
  PreviewSceneComparison(this.reference);

  final PreviewFrameIdentity reference;
  List<PreviewScenePatch>? _patches;
  final _offsets = PreviewSceneOffsetAccumulator();
  bool _failed = false;
  int _compared = 0;
  int _maximumChanged = 0;
  Duration? _worstTime;

  static const _grid = 4;

  bool get needsFrame => !_failed && (_patches == null || _hasTexture);
  bool get _hasTexture => PreviewScenePatch.distributed(_patches ?? const []);

  void markUnavailable() => _failed = true;

  void add(PreviewLumaFrame frame) {
    if (!needsFrame) return;
    if (_patches == null) {
      if (frame.identity != reference) {
        markUnavailable();
        return;
      }
      _patches = _referencePatches(frame);
      return;
    }
    if (!frame.identity.hasSameRaster(reference) || frame.identity == reference) {
      markUnavailable();
      return;
    }
    _compare(frame);
  }

  List<PreviewScenePatch> _referencePatches(PreviewLumaFrame frame) {
    if (frame.width < 32 || frame.height < 32) return [];
    final patches = <PreviewScenePatch>[];
    for (var row = 0; row < _grid; row++) {
      for (var col = 0; col < _grid; col++) {
        final x = (2 * col + 1) * frame.width ~/ (2 * _grid);
        final y = (2 * row + 1) * frame.height ~/ (2 * _grid);
        final patch = PreviewScenePatch.sample(frame, x, y, row ~/ 2 * 2 + col ~/ 2);
        if (patch.textured) patches.add(patch);
      }
    }
    return patches;
  }

  void _compare(PreviewLumaFrame frame) {
    final changed = _patches!.where((patch) =>
      patch.differenceAt(frame, 0, 0) > PreviewScenePatch.maximumDifference,
    ).length;
    _offsets.add(const PreviewSceneTranslation().inspect(_patches!, frame), frame.identity.timestamp);
    _compared++;
    if (changed > _maximumChanged) {
      _maximumChanged = changed;
      _worstTime = frame.identity.timestamp;
    }
  }

  PreviewSceneReport finish(int expectedComparisons) {
    final count = _patches?.length ?? 0;
    if (_failed || _patches == null || expectedComparisons < 1) {
      return PreviewSceneReport._(PreviewSceneStatus.unavailable, count, _compared, null, null);
    }
    if (!_hasTexture) {
      return PreviewSceneReport._(PreviewSceneStatus.insufficientTexture, count, 0, null, null);
    }
    if (_compared != expectedComparisons) {
      return PreviewSceneReport._(PreviewSceneStatus.unavailable, count, _compared, null, null);
    }
    return PreviewSceneReport._(
      PreviewSceneStatus.compared, count, _compared, _maximumChanged, _worstTime, _offsets.finish(),
    );
  }
}
