import 'package:flutter/material.dart';

import '../../app/router.dart';
import '../../domain/services/saved_result_report.dart';
import 'saved_report_actions.dart';
import 'saved_warnings.dart';

class SavedResultDetailScreen extends StatelessWidget {
  const SavedResultDetailScreen({super.key, required this.report});

  final SavedResultReport report;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Saved result')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _measurement(),
        _source(),
        SavedWarnings(warnings: report.warnings),
        const SizedBox(height: 16),
        const Text('Saved fields only. Sensor timing, frame counts and measurement method were not stored. These are experimental estimates, not certified measurements.'),
        const SizedBox(height: 16),
        SavedReportActions(report: report),
      ],
    ),
  );

  Widget _measurement() => Card(
    child: Column(
      children: [
        ListTile(title: const Text('Estimated release speed'), subtitle: Text(_value(report.releaseSpeedKph, 'km/h'))),
        ListTile(title: const Text('Average tracked speed'), subtitle: Text(_value(report.averageSpeedKph, 'km/h'))),
        ListTile(title: const Text('Saved confidence'), subtitle: Text(confidenceLabel(report.record.confidence))),
        ListTile(title: const Text('Calibration distance'), subtitle: Text(_value(report.calibrationDistanceMetres, 'm'))),
      ],
    ),
  );

  Widget _source() => Card(
    child: Column(
      children: [
        ListTile(title: const Text('Saved at'), subtitle: Text(report.record.createdAt.toLocal().toString())),
        ListTile(title: const Text('Nominal source FPS'), subtitle: Text(_value(report.nominalFps, 'FPS'))),
        ListTile(title: const Text('Source location'), subtitle: SelectableText(report.record.videoUri.toString())),
      ],
    ),
  );

  String _value(double? value, String unit) =>
      value == null ? 'Unavailable' : '${value.toStringAsFixed(2)} $unit';
}
