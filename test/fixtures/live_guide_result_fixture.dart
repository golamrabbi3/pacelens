import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/live_guide_result_record.dart';
import 'package:pacelens/domain/services/live_speed_detector.dart';

LiveGuideMeasurement liveMeasurement({
  FrameTimestampSource timingSource = FrameTimestampSource.previewArrival,
}) {
  final detector = LiveSpeedDetector();
  LiveSpeedDetectionUpdate? update;
  for (final (x, ms) in [(0.20, 0), (0.43, 50), (0.66, 100), (0.89, 150)]) {
    update = detector.observeMotion(normalizedX: x, coverage: 0.02,
      timestamp: Duration(milliseconds: ms), distanceMetres: 4,
      timingSource: timingSource);
  }
  return update!.measurement!;
}

LiveGuideResultRecord liveResult({
  String id = 'live-fixture',
  DateTime? createdAt,
  LiveGuideMeasurement? measurement,
  List<String> warnings = const ['Preview arrival only.'],
}) => LiveGuideResultRecord(
  id: id,
  createdAt: createdAt ?? DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7),
  measurement: measurement ?? liveMeasurement(),
  warnings: warnings,
);

/// Deliberately contradictory synthetic snapshot for integrity regressions.
LiveGuideMeasurement inconsistentLiveMeasurement() {
  final original = liveMeasurement();
  return LiveGuideMeasurement(
    distanceMetres: original.distanceMetres,
    elapsed: original.elapsed,
    speedKph: original.speedKph * 2,
    direction: original.direction,
    timingSource: original.timingSource,
    observationCount: original.observationCount,
    maximumObservationGap: original.maximumObservationGap,
    entryBracket: original.entryBracket,
    exitBracket: original.exitBracket,
    peakCoverage: original.peakCoverage,
  );
}
