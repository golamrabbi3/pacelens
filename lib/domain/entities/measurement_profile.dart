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

  // Imported preview assistance is generic, not a specialized classifier.
  bool get supportsPreviewAssistance => mode == MeasurementDetectionMode.automatic;

  String get previewTrackingNotice => switch (mode) {
    MeasurementDetectionMode.automatic =>
      'Generic motion and appearance suggestions require human review.',
    MeasurementDetectionMode.manual => 'Manual point selection only.',
    MeasurementDetectionMode.specialized =>
      'Specialized tracker unavailable; manual point selection only.',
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
