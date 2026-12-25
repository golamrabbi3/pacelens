import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/native_recording_access.dart';
import '../../core/platform/platform_providers.dart';
import '../../domain/entities/camera_capture_profile.dart';
import '../analysis/analysis_controller.dart';
import 'native_recording_controller.dart';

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
    _controller = NativeRecordingController(
      ref.read(highSpeedCameraPlatformProvider),
      const MethodChannelNativeRecordingAccess(),
      widget.profile,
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Native capture (debug)')),
    body: ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _NativeCapturePanel(controller: _controller, onPreview: _openPreview),
    ),
  );
}

class _NativeCapturePanel extends StatelessWidget {
  const _NativeCapturePanel({required this.controller, required this.onPreview});
  final NativeRecordingController controller;
  final VoidCallback onPreview;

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
      if (controller.clip != null) _NativeClipCard(controller: controller),
    ],
  );

  String get _status => switch (controller.phase) {
    NativeRecordingPhase.idle => 'Ready to request permission or start.',
    NativeRecordingPhase.permission => 'Waiting for camera permission.',
    NativeRecordingPhase.starting => 'Opening camera…',
    NativeRecordingPhase.recording => 'Recording requested. Collect after stopping (auto-stop after about 15 seconds).',
    NativeRecordingPhase.stopping => 'Finalizing local recording…',
    NativeRecordingPhase.collected => 'Clip collected; timing unverified.',
    NativeRecordingPhase.discarding => 'Discarding clip…',
    NativeRecordingPhase.inspecting => 'Inspecting local clip…',
    NativeRecordingPhase.previewing => 'Clip retained for frame preview.',
    NativeRecordingPhase.retained => 'Preview finished; cleanup pending.',
    NativeRecordingPhase.error => 'Capture unavailable.',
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
    ],
  );
}

class _NativeClipCard extends StatelessWidget {
  const _NativeClipCard({required this.controller});
  final NativeRecordingController controller;

  @override
  Widget build(BuildContext context) {
    final clip = controller.clip!;
    final cadence = clip.captureCadence;
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${clip.width} × ${clip.height} • ${clip.duration.inMicroseconds / 1000} ms'),
        Text('Container nominal FPS: ${clip.nominalFps?.toStringAsFixed(2) ?? 'unknown'}'),
        Text('Camera result count: ${cadence?.resultCount ?? 'unknown'}'),
        const Text('Preview uses shared local-file inspection. This temporary clip is discarded after preview or on exit.'),
      ],
    )));
  }
}
