import 'dart:convert';

import '../entities/live_guide_result_record.dart';
import 'json_result_report.dart';

/// Portable report of a saved live crossing, not a certified measurement.
/// This schema is distinct from the unchanged legacy analysis report.
class LiveGuideResultReport implements JsonResultReport {
  const LiveGuideResultReport(this.record);

  final LiveGuideResultRecord record;

  @override
  String toJson() {
    if (!record.isStructurallyValid) throw StateError('Invalid live result.');
    return const JsonEncoder.withIndent('  ').convert({
      'schemaVersion': 1,
      'reportType': 'liveGuideCrossing',
      'experimental': true,
      'recordId': record.id,
      'createdAtUtc': record.createdAt.toUtc().toIso8601String(),
      ..._measurementFields(),
      'warnings': record.warnings,
    });
  }

  Map<String, Object> _measurementFields() {
    final measurement = record.measurement;
    return {
      'guideDistanceMetres': measurement.distanceMetres,
      'crossingSpeedKph': measurement.speedKph,
      'crossingDurationUs': measurement.elapsed.inMicroseconds,
      'direction': measurement.direction.name,
      'timingSource': measurement.timingSource.name,
      'motionObservationCount': measurement.observationCount,
      'maximumObservationGapUs': measurement.maximumObservationGap.inMicroseconds,
      'entryBracketUs': measurement.entryBracket.inMicroseconds,
      'exitBracketUs': measurement.exitBracket.inMicroseconds,
      'peakMotionCoverageFraction': measurement.peakCoverage,
    };
  }
}
