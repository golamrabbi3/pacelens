import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path_provider/path_provider.dart';

import '../../core/errors/analysis_error.dart';
import '../../core/platform/saved_result_file_exporter.dart';
import '../../domain/entities/preview_archive_plan.dart';
import '../../domain/entities/preview_evidence_plan.dart';
import '../../domain/services/json_result_report.dart';
import '../../domain/services/preview_evidence_verifier.dart';
import '../../domain/services/preview_projected_rate.dart';
import '../../domain/services/preview_trajectory_preparation.dart';
import '../../domain/services/preview_trajectory_quality.dart';
import '../../domain/services/preview_validation_report.dart';
import 'frame_preview_session.dart';
import 'preview_scene_bundle_exporter.dart';
import 'preview_scene_bundle_archive.dart';

class PreviewEvidenceController extends ChangeNotifier {
  PreviewEvidenceController({
    required this.plan,
    required this.frames,
    required this.isCurrent,
    Future<Directory> Function()? bundleCache,
  }) : _bundleCache = bundleCache ?? _preparedBundleCache;

  static Future<Directory> _preparedBundleCache() async {
    await const SavedResultFileExporter().recoverDebugPreviewCache();
    return getTemporaryDirectory();
  }

  final PreviewEvidencePlan plan;
  final FramePreviewSession frames;
  final bool Function() isCurrent;
  final Future<Directory> Function() _bundleCache;

  bool _closed = false;
  bool _running = false;
  bool _cancelled = false;
  bool _recheckFailed = false;
  int _checked = 0;
  bool _bundleBusy = false;
  bool _bundleCancelled = false;
  bool _archiveSaving = false;
  bool _archiveHandedOff = false;
  Directory? _bundle;
  PreviewArchivePlan? _archivePlan;
  bool _bundleReady = false;
  String? _bundleMessage;
  PreviewEvidenceResult? _result;
  PreviewTrajectoryStatus? _trajectoryStatus;
  PreviewProjectedRate? _projectedRate;

  int get checked => _checked;
  int get total => plan.frames.length;
  bool get isRunning => _running;
  bool get isCancelling => _cancelled && _running;
  bool get recheckFailed => _hasCurrentSource && _recheckFailed;
  PreviewEvidenceResult? get result {
    if (_closed || !isCurrent()) return null;
    if (frames.isSourceInvalidated && _result?.status == PreviewEvidenceStatus.matched) {
      return null;
    }
    return _result;
  }

  bool get _hasCurrentSource => !_closed && isCurrent() && !frames.isSourceInvalidated;

  PreviewTrajectoryStatus? get trajectoryStatus => _hasCurrentSource ? _trajectoryStatus : null;

  PreviewProjectedRate? get projectedRate => _hasCurrentSource ? _projectedRate : null;

  PreviewTrajectoryQuality? get quality => projectedRate?.quality;

  JsonResultReport? get validationReport {
    final matched = _result;
    if (matched == null || !_canExport(matched)) return null;
    final report = _report(matched);
    return _CurrentValidationReport(report, () => _canExport(matched));
  }

  bool _canExport(PreviewEvidenceResult matched) =>
      kDebugMode && !_closed && !_running && !_cancelled && !_bundleBusy &&
      isCurrent() && !frames.isSourceInvalidated && !frames.isBusy &&
      identical(_result, matched) && matched.matchesPlan(plan);

  PreviewValidationReport _report(PreviewEvidenceResult matched) => PreviewValidationReport(
    plan: plan, recheck: matched, profileId: frames.profileId,
    trajectoryStatus: trajectoryStatus, rate: projectedRate,
  );

  bool get isBundleBusy => _bundleBusy;
  bool get isSavingArchive => _archiveSaving;
  bool get isArchiveHandedOff => _archiveHandedOff;
  bool get canCancelBundle => _bundleBusy && !_bundleCancelled &&
      (_bundle == null || (_archiveSaving && !_archiveHandedOff));
  bool get isBundleCancelling => _bundleCancelled && _bundleBusy;
  String? get stagedBundlePath => _bundleReady && !_closed && isCurrent() &&
      !frames.isSourceInvalidated ? _bundle?.path : null;
  String? get bundleMessage => _bundleMessage;
  bool get hasStagedBundle => _bundle != null;

  bool get canStageSceneBundle {
    final matched = _result;
    return kDebugMode && SavedResultFileExporter.isSupported && matched != null &&
        _bundle == null && _canExport(matched) && plan.metadata.localSource != null &&
        plan.frames.length <= FramePreviewSession.maxEvidencePreviewExportFrames &&
        plan.frames.every((frame) => frame.nativeTime?.matchesRounded(frame.timestamp) == true);
  }

  bool get canStageAppearanceBundle => canStageSceneBundle &&
      frames.profile.supportsSeededPreviewAssistance &&
      PreviewArchivePlan.select(plan, includeAppearance: true).additionalFrames.isNotEmpty;

  bool _bundleCurrent(PreviewEvidenceResult matched) =>
      !_closed && !_bundleCancelled && !_cancelled && isCurrent() &&
      !frames.isSourceInvalidated && identical(_result, matched) && matched.matchesPlan(plan);

  Future<void> stageSceneBundle() => _stage(false);

  Future<void> stageAppearanceSceneBundle() => _stage(true);

  Future<void> _stage(bool includeAppearance) async {
    if (includeAppearance ? !canStageAppearanceBundle : !canStageSceneBundle) return;
    final matched = _result!;
    final archive = PreviewArchivePlan.select(plan, includeAppearance: includeAppearance);
    _beginBundleOperation();
    try {
      await _stageBundle(matched, archive);
    } catch (error) {
      _bundleMessage = _stagingFailure(error);
    } finally {
      _finishBundleOperation();
    }
  }

  String _stagingFailure(Object error) {
    if (_bundleCancelled) return 'Preview staging cancelled.';
    if (error is PlatformException && error.code == 'PREVIEW_CACHE_RECOVERY_FAILED') {
      return 'Private preview cache recovery failed. Retry staging after inspecting the cache.';
    }
    return 'Could not stage exact previews.';
  }

  Future<void> _stageBundle(PreviewEvidenceResult matched, PreviewArchivePlan archive) async {
    final parent = await _bundleCache();
    final bundle = await const PreviewSceneBundleExporter().stage(
      parent: parent, report: _report(matched), session: frames, archive: archive,
      shouldContinue: () => _bundleCurrent(matched),
    );
    _bundle = bundle;
    _archivePlan = archive;
    _bundleReady = _bundleCurrent(matched);
    if (!_bundleReady) await _removeBundle(bundle);
  }

  bool get canSaveSceneArchive {
    final matched = _result;
    return SavedResultFileExporter.supportsDebugPreviewArchive &&
        _bundle != null && _archivePlan != null && _bundleReady && matched != null && _canExport(matched);
  }

  bool _archiveCurrent(PreviewEvidenceResult matched) =>
      _bundleReady && _bundleCurrent(matched) && !frames.isBusy;

  Future<void> saveSceneArchive() async {
    if (!canSaveSceneArchive) return;
    final bundle = _bundle!;
    final matched = _result!;
    _archiveSaving = true;
    _beginBundleOperation();
    try {
      await _saveArchive(bundle, matched);
    } catch (_) {
      _bundleMessage ??= _bundleCancelled ? 'Archive preparation cancelled.' : 'Could not save preview archive.';
    } finally {
      _archiveSaving = false;
      _archiveHandedOff = false;
      _finishBundleOperation();
    }
  }

  Future<void> _saveArchive(Directory bundle, PreviewEvidenceResult matched) async {
    final archive = await _prepareArchive(bundle, matched);
    try {
      if (!await frames.checkEvidenceSource(plan) || !_archiveCurrent(matched)) {
        throw StateError('Preview source or review changed.');
      }
      _bundleMessage = await _sendArchive(archive, matched);
    } finally {
      await _cleanTransfer(archive.parent);
    }
  }

  Future<File> _prepareArchive(Directory bundle, PreviewEvidenceResult matched) async {
    try {
      return await const PreviewSceneBundleArchive().build(
        bundle: bundle, report: _report(matched), archive: _archivePlan!,
        shouldContinue: () => _archiveCurrent(matched),
      );
    } catch (_) {
      // Failed build may have left a partial transfer if cleanup failed.
      _bundleReady = false;
      _bundleMessage = 'Archive preparation stopped. Delete staged previews before retrying.';
      rethrow;
    }
  }

  Future<String> _sendArchive(File archive, PreviewEvidenceResult matched) async {
    _archiveHandedOff = true;
    notifyListeners();
    if (!_archiveCurrent(matched)) throw StateError('Review changed.');
    final outcome = await const SavedResultFileExporter().saveDebugPreviewArchive(archive.uri);
    return outcome == SavedReportExportOutcome.saved
        ? 'Preview archive saved.'
        : 'Archive save cancelled.';
  }

  Future<void> _cleanTransfer(Directory transfer) async {
    try {
      await transfer.delete(recursive: true);
    } catch (_) {
      _bundleReady = false;
      _bundleMessage = '${_bundleMessage ?? "Archive transfer did not complete."} '
          'Private cleanup failed. Delete staged previews before retrying.';
    }
  }

  Future<void> discardSceneBundle() async {
    final bundle = _bundle;
    if (_closed || _bundleBusy || bundle == null) return;
    _beginBundleOperation();
    try {
      await _removeBundle(bundle);
    } catch (_) {
      _bundleMessage = 'Could not delete staged previews. Retry deletion.';
    } finally {
      _finishBundleOperation();
    }
  }

  Future<void> _removeBundle(Directory bundle) async {
    await bundle.delete(recursive: true);
    _bundle = null;
    _archivePlan = null;
    _bundleReady = false;
  }

  void _beginBundleOperation() {
    _bundleBusy = true;
    _bundleCancelled = false;
    _bundleMessage = null;
    notifyListeners();
  }

  void _finishBundleOperation() {
    _bundleBusy = false;
    if (!_closed) {
      notifyListeners();
      return;
    }
    final bundle = _bundle;
    _bundle = null;
    _archivePlan = null;
    if (bundle != null) unawaited(_deleteOnClose(bundle));
  }

  void _cancelBundle() {
    if (!canCancelBundle) return;
    _bundleCancelled = true;
    notifyListeners();
  }

  Future<void> _deleteOnClose(Directory bundle) async {
    try {
      if (await bundle.exists()) await bundle.delete(recursive: true);
    } catch (_) {
      debugPrint('Private preview bundle cleanup failed.');
    }
  }

  bool get canStart => !_closed && !_running && !_bundleBusy && _bundle == null &&
      isCurrent() && !frames.isBusy && !frames.isSourceInvalidated;

  Future<void> start() async {
    if (!canStart) return;
    _beginRecheck();
    try {
      await _runRecheck();
    } catch (_) {
      _abortRecheck();
    } finally {
      _running = false;
      if (!_closed) notifyListeners();
    }
  }

  void _beginRecheck() {
    _running = true;
    _checked = 0;
    _result = null;
    _trajectoryStatus = null;
    _projectedRate = null;
    _cancelled = false;
    _recheckFailed = false;
    notifyListeners();
  }

  Future<void> _runRecheck() async {
    final result = await frames.verifyEvidence(
      plan, shouldContinue: _shouldContinue, onProgress: _progress,
    );
    if (_closed) return;
    _checked = result.checked;
    if (result.matchesPlan(plan) && isCurrent() && !frames.isSourceInvalidated) {
      _prepareTrajectory(result);
    }
    _result = result;
  }

  void _abortRecheck() {
    if (_closed) return;
    _recheckFailed = true;
    _result = PreviewEvidenceResult(PreviewEvidenceStatus.interrupted, _checked);
    _trajectoryStatus = null;
    _projectedRate = null;
    debugPrint('Preview evidence recheck ended unexpectedly.');
  }

  bool _shouldContinue() => !_closed && !_cancelled && isCurrent();

  void _progress(int checked) {
    if (_closed) return;
    _checked = checked;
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
    if (!_closed) _cancelBundle();
    if (_closed || !_running || _cancelled) return;
    _cancelled = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    final bundle = _bundle;
    if (bundle != null && !_bundleBusy) unawaited(_deleteOnClose(bundle));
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
