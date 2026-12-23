import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/features/measurement/measurement_profile_controller.dart';

void main() {
  test('registry defines each profile exactly once', () {
    final ids = MeasurementProfile.profiles.map((p) => p.id).toSet();
    expect(ids, MeasurementProfileId.values.toSet());
    expect(MeasurementProfile.forMode(MeasurementDetectionMode.specialized).length, 6);
    expect(MeasurementProfile.byId(MeasurementProfileId.cricket).recommendedFps, 240);
  });

  test('unimplemented trackers never fall back to experimental motion', () {
    for (final profile in MeasurementProfile.profiles) {
      expect(profile.supportsLivePreview,
          profile.id == MeasurementProfileId.automatic);
    }
  });

  test('selection defaults to automatic and persists across readers', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(measurementProfileProvider.notifier);
    expect(container.read(measurementProfileProvider).id, MeasurementProfileId.automatic);
    controller.selectMode(MeasurementDetectionMode.specialized);
    expect(container.read(measurementProfileProvider).id, MeasurementProfileId.cricket);
    controller.select(MeasurementProfileId.tennis);
    expect(container.read(measurementProfileProvider).id, MeasurementProfileId.tennis);
    controller.selectMode(MeasurementDetectionMode.specialized);
    expect(container.read(measurementProfileProvider).id, MeasurementProfileId.tennis);
    controller.selectMode(MeasurementDetectionMode.manual);
    expect(container.read(measurementProfileProvider).id, MeasurementProfileId.manual);
  });
}
