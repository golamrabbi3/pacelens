import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/platform_providers.dart';
import '../../domain/entities/camera_capture_profile.dart';
import '../home/home_screen.dart';
import '../measurement/measurement_profile_controller.dart';
import '../measurement/measurement_profile_selector.dart';

final cameraProfilesProvider = FutureProvider<List<CameraCaptureProfile>>((
  ref,
) {
  return ref.watch(highSpeedCameraPlatformProvider).getSupportedProfiles();
});

class CameraSetupScreen extends ConsumerWidget {
  const CameraSetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(cameraProfilesProvider);
    final selection = ref.watch(measurementProfileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Camera setup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(experimentalWarning),
          const SizedBox(height: 16),
          const MeasurementProfileSelector(),
          const _SetupChecklist(),
          const SizedBox(height: 16),
          Text(
            'Native capability query (not recording)',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          _CameraCapabilityPanel(
            profiles: profiles,
            onRetry: () => ref.invalidate(cameraProfilesProvider),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.videocam),
            label: const Text('Open recording screen'),
            onPressed: selection.supportsLivePreview
                ? () => context.push('/record')
                : null,
          ),
        ],
      ),
    );
  }
}

class _CameraCapabilityPanel extends StatelessWidget {
  const _CameraCapabilityPanel({required this.profiles, required this.onRetry});

  final AsyncValue<List<CameraCaptureProfile>> profiles;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => profiles.when(
    data: _candidateList,
    error: (_, _) => OutlinedButton(
      onPressed: onRetry,
      child: const Text('Could not query camera capabilities. Retry'),
    ),
    loading: () => const Center(child: CircularProgressIndicator()),
  );

  Widget _candidateList(List<CameraCaptureProfile> candidates) {
    if (candidates.isEmpty) {
      return const Text('No candidate at 60 FPS or higher was reported. '
        'Preview mode does not verify its capture rate.');
    }
    return Card(child: ExpansionTile(
      title: Text('${candidates.length} advertised capture '
        '${candidates.length == 1 ? 'candidate' : 'candidates'}'),
      subtitle: const Text('Native recording and sensor cadence are unverified.'),
      children: [for (final profile in candidates) _CaptureCandidateTile(profile: profile)],
    ));
  }
}

class _CaptureCandidateTile extends StatelessWidget {
  const _CaptureCandidateTile({required this.profile});

  final CameraCaptureProfile profile;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.info_outline),
    title: Text(profile.label),
    trailing: kDebugMode && defaultTargetPlatform == TargetPlatform.android &&
        profile.isFixedRecordingCandidate ? IconButton(
      tooltip: 'Open native capture test',
      icon: const Icon(Icons.videocam_outlined),
      onPressed: () => context.push('/native-record', extra: profile),
    ) : null,
    subtitle: Text('Camera ${profile.cameraId} • '
      '${profile.minimumFps.toStringAsFixed(2)}–${profile.maximumFps.toStringAsFixed(2)} FPS ${profile.nativeFormatId == null ? 'advertised' : 'exact duration candidate'}\n'
      '${profile.hasFixedRate ? 'Fixed rate' : 'Variable range'} • '
      '${profile.isHighSpeed ? 'High-speed candidate' : 'Standard candidate'}\n'
      '${_clockLabel()} • Timing unverified'),
  );

  String _clockLabel() => switch (profile.timestampClock) {
    CameraTimestampClock.androidRealtime => 'Android elapsed-realtime clock declared',
    CameraTimestampClock.unknown => 'Sensor clock unknown',
  };
}

class _SetupChecklist extends StatelessWidget {
  const _SetupChecklist();

  @override
  Widget build(BuildContext context) {
    const items = [
      'Mount the phone on a tripod.',
      'Position it side-on to the pitch.',
      'Keep the measurement region visible.',
      'Use bright lighting.',
      'Avoid digital zoom.',
      'Use 120 or 240 FPS.',
      'Record in landscape orientation.',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Before recording',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.check, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(item)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
