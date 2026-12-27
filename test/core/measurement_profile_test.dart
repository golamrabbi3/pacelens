import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/features/measurement/measurement_profile_controller.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';

import '../fixtures/preview_fixture.dart';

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

  test('only automatic permits unseeded generic motion', () {
    for (final profile in MeasurementProfile.profiles) {
      expect(profile.supportsPreviewAssistance, profile.id == MeasurementProfileId.automatic);
      expect(profile.supportsSeededPreviewAssistance, profile.id != MeasurementProfileId.manual);
      expect(profile.requiresStampedSeed, profile.mode == MeasurementDetectionMode.specialized);
      expect(profile.previewTrackingNotice, isNotEmpty);
      if (profile.mode == MeasurementDetectionMode.specialized) {
        expect(profile.previewTrackingNotice, contains(profile.seedTargetInstruction));
        expect(profile.previewTrackingNotice, contains('no specialized classifier'));
      }
    }
  });

  test('import snapshots selection and later changes affect only a new import', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final selection = container.read(measurementProfileProvider.notifier);
    final workflow = container.read(analysisWorkflowProvider.notifier);
    selection.select(MeasurementProfileId.cricket);
    workflow.loadImportedVideo(previewInspection(previewMetadata()));
    selection.select(MeasurementProfileId.automatic);
    expect(container.read(analysisWorkflowProvider).profileId, MeasurementProfileId.cricket);
    workflow.loadImportedVideo(previewInspection(previewMetadata()), profileId: MeasurementProfileId.manual);
    expect(container.read(analysisWorkflowProvider).profileId, MeasurementProfileId.manual);
    workflow.loadImportedVideo(previewInspection(previewMetadata()));
    expect(container.read(analysisWorkflowProvider).profileId, MeasurementProfileId.automatic);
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
