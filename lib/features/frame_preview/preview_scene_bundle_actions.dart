import 'package:flutter/material.dart';

import 'preview_evidence_controller.dart';

/// Explicit debug staging only; no document picker or automatic sharing.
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
            'Images may contain sensitive content. No automatic transfer; '
            'copy using your device debugging tools before leaving this review.'),
        OutlinedButton(
          onPressed: controller.stageSceneBundle,
          child: const Text('Stage private PNG bundle'),
        ),
      ],
    ],
  );

  Widget _busy() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LinearProgressIndicator(),
      Text(controller.hasStagedBundle ? 'Deleting staged previews…' : 'Staging exact previews…'),
      if (!controller.hasStagedBundle)
        TextButton(
          onPressed: controller.isBundleCancelling ? null : controller.cancel,
          child: Text(controller.isBundleCancelling ? 'Stopping after current write…' : 'Cancel staging'),
        ),
    ],
  );

  Widget _staged() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (controller.bundleMessage != null) Text(controller.bundleMessage!),
      if (controller.stagedBundlePath != null) ...[
        const Text('Private bundle staged, not exported. Use device debugging tools to copy '
            'the folder, then delete it here. Leaving this review attempts cleanup.'),
        SelectableText(controller.stagedBundlePath!),
      ],
      TextButton(
        onPressed: controller.discardSceneBundle,
        child: const Text('Delete staged previews'),
      ),
    ],
  );
}
