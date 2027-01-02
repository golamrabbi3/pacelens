import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/native_recording_access.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/platform/saved_result_file_exporter.dart';
import '../../domain/entities/camera_capture_profile.dart';
import '../../domain/entities/recorded_video.dart';
import '../analysis/analysis_controller.dart';
import 'native_recording_controller.dart';
import 'native_capture_evidence_details.dart';
import 'native_capture_report_actions.dart';
import 'native_clip_export_action.dart';

class NativeRecordingScreen extends ConsumerStatefulWidget {
  const NativeRecordingScreen({super.key, required this.profile});
  final CameraCaptureProfile profile;

  @override
  ConsumerState<NativeRecordingScreen> createState() => _NativeRecordingScreenState();
}

class _NativeRecordingScreenState extends ConsumerState<NativeRecordingScreen>
    with WidgetsBindingObserver {
  late final NativeRecordingController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    const access = MethodChannelNativeRecordingAccess();
    _controller = NativeRecordingController(
      ref.read(highSpeedCameraPlatformProvider),
      access,
      widget.profile,
      readStatus: defaultTargetPlatform == TargetPlatform.iOS ? access.readStatus : null,
      saveClip: SavedResultFileExporter.supportsNativeDebugClip
          ? const SavedResultFileExporter().saveNativeDebugClip : null,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _controller.suspend();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openPreview() async {
    final workflow = ref.read(analysisWorkflowProvider.notifier);
    final inspector = ref.read(nativeVideoInspectorProvider);
    final inspection = await _controller.preparePreview(inspector);
    if (inspection == null) return;
    try {
      if (!mounted) return;
      workflow.loadImportedVideo(inspection);
      await context.push('/preview', extra: inspection.metadata);
    } finally {
      try {
        if (mounted) workflow.clearImportedVideo(inspection.metadata);
      } finally {
        await _controller.finishPreview();
      }
    }
  }

  Future<void> _exportClip() async {
    final outcome = await _controller.exportClip();
    if (!mounted || outcome == null) return;
    final message = outcome == SavedReportExportOutcome.saved
        ? 'MP4 copy saved.' : 'Video export cancelled.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Native capture (debug)')),
    body: ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _NativeCapturePanel(
        controller: _controller, onPreview: _openPreview, onExport: _exportClip,
      ),
    ),
  );
}

class _NativeCapturePanel extends StatelessWidget {
  const _NativeCapturePanel({required this.controller, required this.onPreview, required this.onExport});
  final NativeRecordingController controller;
  final VoidCallback onPreview;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(controller.profile.label, style: Theme.of(context).textTheme.titleLarge),
      const Text('Experimental silent capture, no live viewfinder. Set the phone on a tripod and frame the scene beforehand. No speed or verified frame rate will be reported.'),
      const SizedBox(height: 16),
      Text(_status),
      if (controller.error != null) Text(controller.error!),
      const SizedBox(height: 12),
      _NativeCaptureActions(controller: controller, onPreview: onPreview),
      if (controller.clip != null)
        _NativeClipCard(
          clip: controller.clip!,
          canExport: controller.phase == NativeRecordingPhase.collected,
          clipExport: controller.supportsClipExport ? NativeClipExportAction(
            enabled: controller.canExportClip,
            busy: controller.phase == NativeRecordingPhase.exporting,
            onExport: onExport,
          ) : null,
        ),
    ],
  );

  String get _status => switch (controller.phase) {
    NativeRecordingPhase.idle => 'Ready to request permission or start.',
    NativeRecordingPhase.permission => 'Waiting for camera permission.',
    NativeRecordingPhase.starting => 'Opening camera…',
    NativeRecordingPhase.recording => _recordingStatus,
    NativeRecordingPhase.stopping => 'Finalizing local recording…',
    NativeRecordingPhase.collected => 'Clip collected; timing unverified.',
    NativeRecordingPhase.exporting => 'Waiting for video export completion…',
    NativeRecordingPhase.discarding => 'Discarding clip…',
    NativeRecordingPhase.inspecting => 'Inspecting local clip…',
    NativeRecordingPhase.previewing => 'Clip retained for frame preview.',
    NativeRecordingPhase.retained => 'Preview finished; cleanup pending.',
    NativeRecordingPhase.cleaning => 'Waiting for native cleanup…',
    NativeRecordingPhase.cleanupRequired => 'Native cleanup requires retry.',
    NativeRecordingPhase.restartRequired => 'Native capture requires a full app restart.',
    NativeRecordingPhase.error => 'Capture unavailable.',
  };

  String get _recordingStatus => switch (controller.nativeStatus) {
    NativeRecordingStatus.ready => 'Native clip finalized. Collect the clip.',
    NativeRecordingStatus.failed => 'Native capture failed. Stop / collect to clear.',
    NativeRecordingStatus.inactive => 'No active native recording reported. Stop / collect to clear.',
    NativeRecordingStatus.unavailable => 'Native status unavailable. Stop / collect to check.',
    _ => 'Recording requested. Stop to collect; native limits may end capture earlier.',
  };
}

class _NativeCaptureActions extends StatelessWidget {
  const _NativeCaptureActions({required this.controller, required this.onPreview});
  final NativeRecordingController controller;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!controller.permissionGranted)
        OutlinedButton(onPressed: controller.canRequestPermission ? controller.requestPermission : null,
          child: const Text('Grant camera permission')),
      FilledButton(onPressed: controller.canStart ? controller.start : null,
        child: const Text('Start native capture')),
      OutlinedButton(onPressed: controller.phase == NativeRecordingPhase.recording ? controller.stop : null,
        child: const Text('Stop / collect clip')),
      if (controller.phase == NativeRecordingPhase.collected) ...[
        FilledButton(onPressed: onPreview, child: const Text('Preview & calibrate clip')),
        OutlinedButton(onPressed: controller.discard, child: const Text('Discard clip')),
      ],
      if (controller.phase == NativeRecordingPhase.retained)
        OutlinedButton(onPressed: controller.finishPreview, child: const Text('Retry cleanup')),
      if (controller.phase == NativeRecordingPhase.cleanupRequired)
        OutlinedButton(onPressed: controller.retryCleanup, child: const Text('Retry native cleanup')),
    ],
  );
}

class _NativeClipCard extends StatelessWidget {
  const _NativeClipCard({required this.clip, required this.canExport, this.clipExport});
  final RecordedVideo clip;
  final bool canExport;
  final Widget? clipExport;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${clip.width} × ${clip.height} • ${clip.duration.inMicroseconds / 1000} ms'),
          NativeCaptureEvidenceDetails(clip: clip),
          NativeCaptureReportActions(clip: clip, enabled: canExport),
          if (clipExport != null) clipExport!,
          const Text('Preview uses shared local-file inspection. This temporary clip is discarded after preview or on exit.'),
        ],
      ),
    ),
  );
}
