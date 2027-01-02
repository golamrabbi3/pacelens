import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/speed_analysis_result.dart';
import 'package:pacelens/domain/services/saved_result_report.dart';

import '../fixtures/saved_result_fixture.dart';

void main() {
  test('versioned JSON carries stored values without video path or invented timing', () {
    final report = SavedResultReport(savedResult());
    final json = jsonDecode(report.toJson()) as Map<String, dynamic>;
    expect(json, {
      'schemaVersion': 1,
      'recordId': 'saved-fixture-id',
      'createdAtUtc': '2026-01-02T03:04:05.000Z',
      'sourceNominalFps': 119.88,
      'calibrationDistanceMetres': 8.0,
      'releaseSpeedKph': 128.5,
      'averageSpeedKph': 118.25,
      'savedConfidence': 'medium',
      'warnings': ['Review the "side-on" camera placement.'],
    });
    expect(report.toJson(), isNot(contains('/private/user')));
  });

  test('failed confidence suppresses even legacy non-null speed values', () {
    final report = SavedResultReport(savedResult(confidence: AnalysisConfidence.failed));
    final json = jsonDecode(report.toJson()) as Map<String, dynamic>;
    expect(json['savedConfidence'], 'failed');
    expect(json['releaseSpeedKph'], isNull);
    expect(json['averageSpeedKph'], isNull);
  });

  test('missing, nonfinite and nonpositive stored values are unavailable', () {
    for (final value in <double?>[null, double.nan, double.infinity, -1, 0]) {
      final report = SavedResultReport(savedResult(releaseSpeedKph: value,
        sourceFps: value ?? 0, calibrationDistanceMetres: value ?? 0));
      final json = jsonDecode(report.toJson()) as Map<String, dynamic>;
      expect(json['releaseSpeedKph'], isNull);
      expect(json['averageSpeedKph'], isNull);
      expect(json['sourceNominalFps'], isNull);
      expect(json['calibrationDistanceMetres'], isNull);
    }
  });

  test('invalid average alone does not conceal a valid release estimate', () {
    final report = SavedResultReport(savedResult(averageSpeedKph: double.nan));
    expect(report.releaseSpeedKph, 128.5);
    expect(report.averageSpeedKph, isNull);
  });

  test('warning list is a read-only report snapshot', () {
    final warnings = ['first', 'second'];
    final report = SavedResultReport(savedResult(warnings: warnings));
    warnings.clear();
    expect(report.warnings, ['first', 'second']);
    expect(() => report.warnings.clear(), throwsUnsupportedError);
  });
}
