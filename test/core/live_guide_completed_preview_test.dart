import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/live_guide_result_record.dart';

import '../fixtures/live_guide_result_fixture.dart';

void main() {
  test('retains the completed preview, actual supplied UTC time and warnings', () {
    final measurement = liveMeasurement();
    final createdAt = DateTime(2026, 1, 2, 3, 4, 5, 6, 7);
    final record = LiveGuideResultRecord.completedPreview(
      id: 'attempt-1', createdAt: createdAt, measurement: measurement,
    )!;
    expect(record.id, 'attempt-1');
    expect(record.createdAt, createdAt.toUtc());
    expect(record.createdAt.isUtc, isTrue);
    expect(record.measurement, same(measurement));
    expect(record.warnings, contains('Preview arrival timing, not sensor timestamps.'));
    expect(record.warnings.join(' '), contains('physical accuracy are not verified'));
    expect(() => record.warnings.clear(), throwsUnsupportedError);
  });

  test('does not present missing or non-preview evidence as a preview result', () {
    final createdAt = DateTime.utc(2026);
    for (final measurement in [
      null, liveMeasurement(timingSource: FrameTimestampSource.unknown),
    ]) {
      expect(LiveGuideResultRecord.completedPreview(
        id: 'attempt-2', createdAt: createdAt, measurement: measurement,
      ), isNull);
    }
  });

  test('does not create a savable result from contradictory arithmetic', () {
    expect(LiveGuideResultRecord.completedPreview(
      id: 'attempt-3', createdAt: DateTime.utc(2026),
      measurement: inconsistentLiveMeasurement(),
    ), isNull);
  });

  test('does not create a savable result with an invalid ID', () {
    expect(LiveGuideResultRecord.completedPreview(
      id: ' ', createdAt: DateTime.utc(2026), measurement: liveMeasurement(),
    ), isNull);
  });
}
