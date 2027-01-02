import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/services/preview_evidence_verifier.dart';
import '../../domain/services/preview_projected_rate.dart';
import '../../domain/services/preview_trajectory_preparation.dart';
import '../history/saved_report_actions.dart';
import 'frame_seek_controls.dart';
import 'preview_evidence_controller.dart';
import 'preview_scene_panel.dart';
import 'preview_scene_bundle_actions.dart';
import 'preview_trajectory_quality_panel.dart';

class PreviewEvidencePanel extends StatelessWidget {
  const PreviewEvidencePanel({
    super.key,
    required this.controller,
    required this.onClose,
  });

  final PreviewEvidenceController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.frames]),
    builder: (context, _) => _content(),
  );

  Widget _content() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text('Recheck saved preview identities'),
      const Text('Checks calibration and accepted point imagery again. '
          'Not a device timing, camera stability or physical accuracy test.'),
      if (controller.isCurrent() && !controller.frames.isSourceInvalidated) ...[
        LinearProgressIndicator(value: controller.checked / controller.total),
        Text('${controller.checked} of ${controller.total} unique previews matched'),
      ],
      if (controller.isRunning) _runningControls() else _finishedControls(),
    ],
  );

  Widget _runningControls() => TextButton(
    onPressed: controller.isCancelling ? null : controller.cancel,
    child: Text(controller.isCancelling ? 'Stopping after current request…' : 'Cancel recheck'),
  );

  Widget _finishedControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(_status()),
      if (!controller.frames.isSourceInvalidated && controller.result?.scene != null)
        PreviewScenePanel(report: controller.result!.scene!),
      if (controller.trajectoryStatus != null) Text(_trajectoryStatus(controller.trajectoryStatus!)),
      if (controller.trajectoryStatus == PreviewTrajectoryStatus.prepared)
        _quality(),
      if (kDebugMode && controller.projectedRate != null)
        _rate(controller.projectedRate!),
      if (kDebugMode) _validationExport(),
      if (kDebugMode) PreviewSceneBundleActions(controller: controller),
      if (controller.result?.status != PreviewEvidenceStatus.matched && controller.canStart)
        OutlinedButton(onPressed: controller.start, child: const Text('Retry recheck')),
      TextButton(onPressed: controller.isBundleBusy ? null : onClose, child: const Text('Back to editing')),
    ],
  );

  Widget _quality() {
    final report = controller.quality;
    return report == null
        ? const Text('Mathematical quality diagnostics unavailable. Review the points.')
        : PreviewTrajectoryQualityPanel(report: report);
  }

  Widget _validationExport() {
    final report = controller.validationReport;
    if (report == null) return const SizedBox.shrink();
    return SavedReportActions(
      report: report,
      description: 'Export debug validation evidence, not a speed result. '
          'Includes reviewed coordinates, preview fingerprints and native timing; '
          'no source path or video bytes. Clipboard or destination may sync.',
    );
  }

  Widget _rate(PreviewProjectedRate report) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Debug projected rate (not a physical speed measurement)'),
      if (report.magnitudeKph != null)
        Text('${report.magnitudeKph!.toStringAsFixed(1)} km/h along calibration axis'),
      Text(_rateStatus(report.status)),
      const Text('Native presentation time and a side-on scale model only. No device timing, identity, depth or reference accuracy established.'),
    ],
  );

  String _rateStatus(PreviewProjectedRateStatus status) => switch (status) {
    PreviewProjectedRateStatus.recheckRequired => 'Recheck the same plan.',
    PreviewProjectedRateStatus.timingMetadataUnsupported => 'Timing metadata is not eligible.',
    PreviewProjectedRateStatus.incompleteReview => 'Review every indexed candidate and resolve excluded points.',
    PreviewProjectedRateStatus.mathematicalIssues => 'Resolve trajectory input issues.',
    PreviewProjectedRateStatus.ambiguousDisplacement => 'Displacement is ambiguous under the one-bin edit scenario.',
    PreviewProjectedRateStatus.sceneUnverified => 'Complete zero-offset scene evidence unavailable.',
    PreviewProjectedRateStatus.available => 'Draft mathematical gates passed; not validated speed.',
  };

  String _trajectoryStatus(PreviewTrajectoryStatus status) => switch (status) {
    PreviewTrajectoryStatus.prepared => 'Mapped trajectory inputs prepared. Physical timing, camera stability and measurement quality still need validation. No speed estimate available for production.',
    PreviewTrajectoryStatus.recheckRequired => 'Recheck the current saved imagery first.',
    PreviewTrajectoryStatus.sourceStampRequired => 'Reimport the local video to establish source change checks.',
    PreviewTrajectoryStatus.timestampIndexRequired => 'Load sample timestamps before rechecking trajectory inputs.',
    PreviewTrajectoryStatus.nativeTimeMismatch => 'Calibration or accepted points do not match native candidate times.',
    PreviewTrajectoryStatus.unsupportedGeometry => 'Reported decoder geometry or pixel aspect is missing or inconsistent.',
    PreviewTrajectoryStatus.invalidMappedCoordinates => 'Mapped calibration or trajectory coordinates are invalid. Review the saved points.',
  };

  String _status() {
    if (!controller.isCurrent()) return 'Evidence changed. Start a new recheck.';
    if (controller.frames.isSourceInvalidated) return 'Local video changed or is unavailable. Reimport the video.';
    if (controller.recheckFailed) return 'Recheck could not complete. Retry or reimport the video.';
    final result = controller.result;
    return switch (result?.status) {
      PreviewEvidenceStatus.matched => 'All requested identities matched during this check.',
      PreviewEvidenceStatus.failed => 'Recheck failed at '
          '${previewTimeLabel(result!.failedFrame!.timestamp)} ms. '
          '${controller.frames.error ?? "No exact preview returned."}',
      _ => 'Recheck interrupted. No complete match established.',
    };
  }
}
