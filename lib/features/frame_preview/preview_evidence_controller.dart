import 'package:flutter/foundation.dart';

import '../../core/errors/analysis_error.dart';
import '../../domain/entities/preview_evidence_plan.dart';
import '../../domain/services/json_result_report.dart';
import '../../domain/services/preview_evidence_verifier.dart';
import '../../domain/services/preview_projected_rate.dart';
import '../../domain/services/preview_trajectory_preparation.dart';
import '../../domain/services/preview_trajectory_quality.dart';
import '../../domain/services/preview_validation_report.dart';
import 'frame_preview_session.dart';

class PreviewEvidenceController extends ChangeNotifier {
  PreviewEvidenceController({
    required this.plan,
    required this.frames,
    required this.isCurrent,
  });

  final PreviewEvidencePlan plan;
  final FramePreviewSession frames;
  final bool Function() isCurrent;

  bool _closed = false;
  bool _running = false;
  bool _cancelled = false;
  int _checked = 0;
  PreviewEvidenceResult? _result;
  PreviewTrajectoryStatus? _trajectoryStatus;
  PreviewProjectedRate? _projectedRate;

  int get checked => _checked;
  int get total => plan.frames.length;
  bool get isRunning => _running;
  bool get isCancelling => _cancelled && _running;
  PreviewEvidenceResult? get result => isCurrent() ? _result : null;

  PreviewTrajectoryStatus? get trajectoryStatus =>
      isCurrent() && !frames.isSourceInvalidated ? _trajectoryStatus : null;

  PreviewProjectedRate? get projectedRate =>
      isCurrent() && !frames.isSourceInvalidated ? _projectedRate : null;

  PreviewTrajectoryQuality? get quality => projectedRate?.quality;

  JsonResultReport? get validationReport {
    final matched = _result;
    if (matched == null || !_canExport(matched)) return null;
    final report = PreviewValidationReport(
      plan: plan, recheck: matched, profileId: frames.profileId,
      trajectoryStatus: trajectoryStatus, rate: projectedRate,
    );
    return _CurrentValidationReport(report, () => _canExport(matched));
  }

  bool _canExport(PreviewEvidenceResult matched) =>
      kDebugMode && !_closed && !_running && !_cancelled &&
      isCurrent() && !frames.isSourceInvalidated && !frames.isBusy &&
      identical(_result, matched) && matched.matchesPlan(plan);

  Future<void> start() async {
    if (_closed || _running) return;
    _running = true;
    _checked = 0;
    _result = null;
    _trajectoryStatus = null;
    _projectedRate = null;
    _cancelled = false;
    notifyListeners();
    final result = await frames.verifyEvidence(
      plan, shouldContinue: _shouldContinue, onProgress: _progress,
    );
    if (!_closed) _complete(result);
  }

  bool _shouldContinue() => !_closed && !_cancelled && isCurrent();

  void _progress(int checked) {
    if (_closed) return;
    _checked = checked;
    notifyListeners();
  }

  void _complete(PreviewEvidenceResult result) {
    _running = false;
    _result = result;
    _checked = result.checked;
    if (result.matchesPlan(plan) && isCurrent() && !frames.isSourceInvalidated) {
      _prepareTrajectory(result);
    }
    notifyListeners();
  }

  void _prepareTrajectory(PreviewEvidenceResult result) {
    final preparation = PreviewTrajectoryPreparation.prepare(
      plan: plan, recheck: result, index: frames.timestampIndex,
    );
    _trajectoryStatus = preparation.status;
    final data = preparation.data;
    if (data == null) return;
    try {
      _projectedRate = PreviewProjectedRate.inspect(data: data, recheck: result);
    } on AnalysisError {
      _projectedRate = null;
    }
  }

  void cancel() {
    if (_closed || !_running || _cancelled) return;
    _cancelled = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// A previously rendered action cannot serialize a replaced or closed review.
class _CurrentValidationReport implements JsonResultReport {
  const _CurrentValidationReport(this.report, this.isCurrent);

  final PreviewValidationReport report;
  final bool Function() isCurrent;

  @override
  String toJson() {
    if (!isCurrent()) throw StateError('Review changed. Recheck before export.');
    return report.toJson();
  }
}
