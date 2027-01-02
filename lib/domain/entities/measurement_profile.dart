enum MeasurementDetectionMode { automatic, specialized, manual }

enum MeasurementProfileId {
  automatic,
  cricket,
  football,
  tennis,
  running,
  cycling,
  vehicle,
  manual,
}

class MeasurementProfile {
  const MeasurementProfile({
    required this.id,
    required this.mode,
    required this.recommendedFps,
  });

  final MeasurementProfileId id;
  final MeasurementDetectionMode mode;
  final int recommendedFps;

  // Only the experimental preview motion detector exists today.
  // A specialized or manual tracker must never fall back silently to it.
  bool get supportsLivePreview => mode == MeasurementDetectionMode.automatic;

  // Unseeded generic motion regions remain Automatic-only.
  bool get supportsPreviewAssistance => mode == MeasurementDetectionMode.automatic;

  // Explicitly reviewed seeds may use shared appearance matching. This is
  // not specialized object recognition, and Manual never invokes a tracker.
  bool get supportsSeededPreviewAssistance => mode != MeasurementDetectionMode.manual;

  bool get requiresStampedSeed => mode == MeasurementDetectionMode.specialized;

  String get previewTrackingNotice => switch (mode) {
    MeasurementDetectionMode.automatic =>
      'Generic motion and appearance suggestions require human review.',
    MeasurementDetectionMode.manual => 'Manual point selection only.',
    MeasurementDetectionMode.specialized =>
      '$seedTargetInstruction Shared appearance suggestions require an accepted '
      'seed and source stamp. Review every sample; no specialized classifier.',
  };

  String get seedTargetInstruction => switch (id) {
    MeasurementProfileId.cricket => 'Select the same cricket ball.',
    MeasurementProfileId.football => 'Select the same football.',
    MeasurementProfileId.tennis => 'Select the same tennis ball.',
    MeasurementProfileId.running => 'Select a consistent visible landmark on the runner.',
    MeasurementProfileId.cycling => 'Select a consistent visible landmark on the cyclist.',
    MeasurementProfileId.vehicle => 'Select a consistent visible landmark on the vehicle.',
    _ => 'Select the same object.',
  };

  static const profiles = [
    MeasurementProfile(
      id: MeasurementProfileId.automatic,
      mode: MeasurementDetectionMode.automatic,
      recommendedFps: 60,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.cricket,
      mode: MeasurementDetectionMode.specialized,
      recommendedFps: 240,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.football,
      mode: MeasurementDetectionMode.specialized,
      recommendedFps: 120,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.tennis,
      mode: MeasurementDetectionMode.specialized,
      recommendedFps: 240,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.running,
      mode: MeasurementDetectionMode.specialized,
      recommendedFps: 60,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.cycling,
      mode: MeasurementDetectionMode.specialized,
      recommendedFps: 60,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.vehicle,
      mode: MeasurementDetectionMode.specialized,
      recommendedFps: 60,
    ),
    MeasurementProfile(
      id: MeasurementProfileId.manual,
      mode: MeasurementDetectionMode.manual,
      recommendedFps: 120,
    ),
  ];

  static MeasurementProfile byId(MeasurementProfileId id) =>
      profiles.firstWhere((profile) => profile.id == id);

  static List<MeasurementProfile> forMode(MeasurementDetectionMode mode) =>
      profiles.where((profile) => profile.mode == mode).toList(growable: false);
}
