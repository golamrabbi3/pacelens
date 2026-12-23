import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/measurement_profile.dart';
import 'measurement_profile_controller.dart';

class MeasurementProfileSelector extends ConsumerWidget {
  const MeasurementProfileSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(measurementProfileProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Measurement profile', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _ModeSelector(profile: profile),
            if (profile.mode == MeasurementDetectionMode.specialized)
              _SpecializedSelector(profile: profile),
            _ProfileAvailability(profile: profile),
          ],
        ),
      ),
    );
  }
}

class _ModeSelector extends ConsumerWidget {
  const _ModeSelector({required this.profile});
  final MeasurementProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final mode in MeasurementDetectionMode.values)
          ChoiceChip(
            label: Text(_modeLabel(mode)),
            selected: profile.mode == mode,
            onSelected: (_) => ref
                .read(measurementProfileProvider.notifier).selectMode(mode),
          ),
      ],
    );
  }
}

class _SpecializedSelector extends ConsumerWidget {
  const _SpecializedSelector({required this.profile});
  final MeasurementProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DropdownButton<MeasurementProfileId>(
      value: profile.id,
      isExpanded: true,
      items: MeasurementProfile.forMode(MeasurementDetectionMode.specialized)
          .map((p) => DropdownMenuItem(value: p.id, child: Text(_profileLabel(p.id))))
          .toList(),
      onChanged: (id) {
        if (id != null) ref.read(measurementProfileProvider.notifier).select(id);
      },
    );
  }
}

class _ProfileAvailability extends StatelessWidget {
  const _ProfileAvailability({required this.profile});
  final MeasurementProfile profile;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Recommended capture: ${profile.recommendedFps} FPS'),
        const SizedBox(height: 4),
        Text(profile.supportsLivePreview
            ? 'Experimental general-motion preview. Object identity is not verified.'
            : 'Tracker not implemented yet. Live measurement is unavailable for this profile.'),
        const Text('Capture recommendation is not a verified camera frame rate.'),
      ],
    );
  }
}

String _modeLabel(MeasurementDetectionMode mode) => switch (mode) {
  MeasurementDetectionMode.automatic => 'Automatic',
  MeasurementDetectionMode.specialized => 'Specialized',
  MeasurementDetectionMode.manual => 'Manual',
};

String _profileLabel(MeasurementProfileId id) => switch (id) {
  MeasurementProfileId.automatic => 'Automatic motion',
  MeasurementProfileId.cricket => 'Cricket',
  MeasurementProfileId.football => 'Football',
  MeasurementProfileId.tennis => 'Tennis',
  MeasurementProfileId.running => 'Running',
  MeasurementProfileId.cycling => 'Cycling',
  MeasurementProfileId.vehicle => 'Vehicle',
  MeasurementProfileId.manual => 'Manual object selection',
};
