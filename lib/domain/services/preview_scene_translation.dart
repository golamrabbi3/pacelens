import '../entities/preview_luma_frame.dart';
import 'preview_scene_patch.dart';

/// Integer shift in upright preview pixels, not calibrated scene or camera motion.
typedef PreviewSceneShift = (int dx, int dy);

/// Bounded translation evidence from distinct patch minima. Ambiguous,
/// poor-fit and search-edge matches do not vote. Withholding a shift is
/// intentional; these draft thresholds are not device-validated.
class PreviewSceneTranslation {
  const PreviewSceneTranslation();

  static const searchRadius = 3;
  static const _minimumMargin = 4.0;

  PreviewSceneShift? inspect(List<PreviewScenePatch> patches, PreviewLumaFrame frame) {
    final votes = <PreviewSceneShift, List<PreviewScenePatch>>{};
    for (final patch in patches) {
      final shift = _match(patch, frame);
      if (shift != null) (votes[shift] ??= []).add(patch);
    }
    for (final entry in votes.entries) {
      if (_agrees(entry.value, patches.length)) return entry.key;
    }
    return null;
  }

  bool _agrees(List<PreviewScenePatch> votes, int total) =>
      votes.length * 3 >= total * 2 && PreviewScenePatch.distributed(votes);

  PreviewSceneShift? _match(PreviewScenePatch patch, PreviewLumaFrame frame) {
    if (!patch.supportsSearch(frame, searchRadius)) return null;
    final minima = _ShiftMinima();
    for (var dy = -searchRadius; dy <= searchRadius; dy++) {
      for (var dx = -searchRadius; dx <= searchRadius; dx++) {
        minima.add((dx, dy), patch.differenceAt(frame, dx, dy));
      }
    }
    final shift = minima.shift;
    if (shift == null || minima.best > PreviewScenePatch.maximumDifference ||
        minima.second - minima.best < _minimumMargin || _atBoundary(shift)) return null;
    return shift;
  }

  bool _atBoundary(PreviewSceneShift shift) =>
      shift.$1.abs() == searchRadius || shift.$2.abs() == searchRadius;
}

class _ShiftMinima {
  PreviewSceneShift? shift;
  double best = double.infinity;
  double second = double.infinity;

  void add(PreviewSceneShift candidate, double difference) {
    if (difference < best) {
      second = best;
      best = difference;
      shift = candidate;
    } else if (difference < second) {
      second = difference;
    }
  }
}

/// Summary from the completed checked frame set. Null maximum means no
/// frame had sufficient coherent translation evidence, not zero movement.
class PreviewSceneOffsetSummary {
  const PreviewSceneOffsetSummary(this.coherentFrames, this.largestShift, this.time);

  final int coherentFrames;
  final PreviewSceneShift? largestShift;
  final Duration? time;
}

class PreviewSceneOffsetAccumulator {
  int _coherentFrames = 0;
  PreviewSceneShift? _largest;
  Duration? _time;

  void add(PreviewSceneShift? shift, Duration time) {
    if (shift == null) return;
    _coherentFrames++;
    if (_largest == null || _squared(shift) > _squared(_largest!)) {
      _largest = shift;
      _time = time;
    }
  }

  int _squared(PreviewSceneShift shift) => shift.$1 * shift.$1 + shift.$2 * shift.$2;

  PreviewSceneOffsetSummary finish() => PreviewSceneOffsetSummary(_coherentFrames, _largest, _time);
}
