import 'package:flutter/material.dart';

import '../../domain/services/preview_evidence_verifier.dart';
import 'frame_seek_controls.dart';
import 'preview_evidence_controller.dart';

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
    listenable: controller,
    builder: (context, _) => _content(),
  );

  Widget _content() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text('Recheck saved preview identities'),
      const Text('Checks calibration and accepted point imagery again. '
          'Not a device timing, camera stability or physical accuracy test.'),
      if (controller.isCurrent()) ...[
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
      if (controller.result?.status != PreviewEvidenceStatus.matched &&
          controller.isCurrent())
        OutlinedButton(onPressed: controller.start, child: const Text('Retry recheck')),
      TextButton(onPressed: onClose, child: const Text('Back to editing')),
    ],
  );

  String _status() {
    if (!controller.isCurrent()) return 'Evidence changed. Start a new recheck.';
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
