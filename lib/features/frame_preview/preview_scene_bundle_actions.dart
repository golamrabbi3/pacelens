import 'package:flutter/material.dart';

import 'preview_evidence_controller.dart';

/// Explicit debug staging and user-selected archive transfer.
class PreviewSceneBundleActions extends StatelessWidget {
  const PreviewSceneBundleActions({super.key, required this.controller});

  final PreviewEvidenceController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.isBundleBusy) return _busy();
    if (controller.hasStagedBundle) return _staged();
    if (!controller.canStageSceneBundle && controller.bundleMessage == null) {
      return const SizedBox.shrink();
    }
    return _ready();
  }

  Widget _ready() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (controller.bundleMessage != null) Text(controller.bundleMessage!),
      if (controller.canStageSceneBundle) ...[
        const Text('Debug only: stage exact preview PNGs and report in private temporary storage. '
            'Images may contain sensitive content. Nothing is transferred automatically.'),
        OutlinedButton(
          onPressed: controller.stageSceneBundle,
          child: const Text('Stage private PNG bundle'),
        ),
        if (controller.canStageAppearanceBundle) _appearanceOption(),
      ],
    ],
  );

  Widget _appearanceOption() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Optional: include eligible historical or nonaccepted review images. '
          'These are not additional measurement evidence.'),
      OutlinedButton(
        onPressed: controller.stageAppearanceSceneBundle,
        child: const Text('Stage bundle with extra review PNGs'),
      ),
    ],
  );

  Widget _busy() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LinearProgressIndicator(),
      Text(_busyLabel()),
      if (controller.canCancelBundle || controller.isBundleCancelling)
        TextButton(
          onPressed: controller.isBundleCancelling ? null : controller.cancel,
          child: Text(controller.isBundleCancelling ? 'Stopping after current write…' :
              controller.isSavingArchive ? 'Cancel preparation' : 'Cancel staging'),
        ),
    ],
  );

  Widget _staged() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (controller.bundleMessage != null) Text(controller.bundleMessage!),
      if (controller.stagedBundlePath != null) ...[
        const Text('Private bundle staged locally. Saving creates a separate archive. '
            'Leaving this review attempts cleanup.'),
        SelectableText(controller.stagedBundlePath!),
      ],
      if (controller.canSaveSceneArchive) _saveArchive(),
      TextButton(
        onPressed: controller.discardSceneBundle,
        child: const Text('Delete staged previews'),
      ),
    ],
  );

  String _busyLabel() {
    if (controller.isSavingArchive) {
      return controller.isArchiveHandedOff ? 'Waiting for document save…' : 'Preparing archive…';
    }
    return controller.hasStagedBundle ? 'Deleting staged previews…' : 'Staging exact previews…';
  }

  Widget _saveArchive() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Save exact PNGs and report to a destination you select. '
          'The destination may sync. Only transfer if you consent.'),
      OutlinedButton(
        onPressed: controller.saveSceneArchive,
        child: const Text('Save TAR archive'),
      ),
    ],
  );

}
