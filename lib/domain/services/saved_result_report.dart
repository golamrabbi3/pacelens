import 'dart:convert';

import '../entities/delivery_result_record.dart';
import '../entities/speed_analysis_result.dart';
import 'json_result_report.dart';

/// Read-only report of fields actually stored in the legacy history schema.
/// No physical timing, observation count or measurement method is inferred.
class SavedResultReport implements JsonResultReport {
  SavedResultReport(this.record) : warnings = List.unmodifiable(record.warnings);

  final DeliveryResultRecord record;
  final List<String> warnings;

  double? get releaseSpeedKph => record.confidence == AnalysisConfidence.failed
      ? null : _positive(record.releaseSpeedKph);

  double? get averageSpeedKph =>
      releaseSpeedKph == null ? null : _positive(record.averageSpeedKph);

  double? get nominalFps => _positive(record.sourceFps);
  double? get calibrationDistanceMetres => _positive(record.calibrationDistanceMetres);

  static double? _positive(double? value) =>
      value != null && value.isFinite && value > 0 ? value : null;

  /// Portable local JSON: omit source path and video bytes by default.
  @override
  String toJson() => const JsonEncoder.withIndent('  ').convert({
    'schemaVersion': 1,
    'recordId': record.id,
    'createdAtUtc': record.createdAt.toUtc().toIso8601String(),
    'sourceNominalFps': nominalFps,
    'calibrationDistanceMetres': calibrationDistanceMetres,
    'releaseSpeedKph': releaseSpeedKph,
    'averageSpeedKph': averageSpeedKph,
    'savedConfidence': record.confidence.name,
    'warnings': warnings,
  });
}
