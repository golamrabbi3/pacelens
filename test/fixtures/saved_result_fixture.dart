import 'package:pacelens/domain/entities/delivery_result_record.dart';
import 'package:pacelens/domain/entities/speed_analysis_result.dart';

DeliveryResultRecord savedResult({
  String id = 'saved-fixture-id',
  DateTime? createdAt,
  AnalysisConfidence confidence = AnalysisConfidence.medium,
  double? releaseSpeedKph = 128.5,
  double? averageSpeedKph = 118.25,
  double sourceFps = 119.88,
  double calibrationDistanceMetres = 8,
  List<String> warnings = const ['Review the "side-on" camera placement.'],
}) => DeliveryResultRecord(
  id: id,
  createdAt: createdAt ?? DateTime.utc(2026, 1, 2, 3, 4, 5),
  videoUri: Uri.file('/private/user/recording.mp4'),
  sourceFps: sourceFps,
  calibrationDistanceMetres: calibrationDistanceMetres,
  releaseSpeedKph: releaseSpeedKph,
  averageSpeedKph: averageSpeedKph,
  confidence: confidence,
  warnings: warnings,
);
