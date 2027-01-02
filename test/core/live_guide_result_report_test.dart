import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/live_guide_measurement.dart';
import 'package:pacelens/domain/services/live_guide_result_report.dart';

import '../fixtures/live_guide_result_fixture.dart';

const _crossing = LiveGuideMeasurement(
  distanceMetres: 4.5,
  elapsed: Duration(microseconds: 150000),
  speedKph: 108.0,
  direction: LiveSpeedDirection.rightToLeft,
  timingSource: FrameTimestampSource.previewArrival,
  observationCount: 4,
  maximumObservationGap: Duration(microseconds: 60000),
  entryBracket: Duration(microseconds: 40000),
  exitBracket: Duration(microseconds: 50000),
  peakCoverage: 0.035,
);

void main() {
  test('versioned live report includes exact stored evidence and no legacy fields', () {
    final record = liveResult(measurement: _crossing, warnings: ['বাংলা', 'Preview only.']);
    final json = jsonDecode(LiveGuideResultReport(record).toJson());
    expect(json, {
      'schemaVersion': 1,
      'reportType': 'liveGuideCrossing',
      'experimental': true,
      'recordId': 'live-fixture',
      'createdAtUtc': '2026-01-02T03:04:05.006007Z',
      'guideDistanceMetres': 4.5,
      'crossingSpeedKph': 108.0,
      'crossingDurationUs': 150000,
      'direction': 'rightToLeft',
      'timingSource': 'previewArrival',
      'motionObservationCount': 4,
      'maximumObservationGapUs': 60000,
      'entryBracketUs': 40000,
      'exitBracketUs': 50000,
      'peakMotionCoverageFraction': 0.035,
      'warnings': ['বাংলা', 'Preview only.'],
    });
  });

  test('unknown timing remains unknown rather than inventing a sensor source', () {
    final record = liveResult(
      measurement: liveMeasurement(timingSource: FrameTimestampSource.unknown),
    );
    final json = jsonDecode(LiveGuideResultReport(record).toJson()) as Map<String, dynamic>;
    expect(json['timingSource'], 'unknown');
    for (final field in ['sourceNominalFps', 'releaseSpeedKph', 'savedConfidence',
        'videoUri', 'videoBytes', 'sensorTimestampUs']) {
      expect(json.containsKey(field), isFalse);
    }
  });

  test('contradictory crossing speed cannot be exported as evidence', () {
    final report = LiveGuideResultReport(liveResult(measurement: inconsistentLiveMeasurement()));
    expect(report.toJson, throwsStateError);
  });

  test('invalid stored record fails closed instead of serializing partial evidence', () {
    final report = LiveGuideResultReport(liveResult(id: ' '));
    expect(report.toJson, throwsStateError);
  });
}
