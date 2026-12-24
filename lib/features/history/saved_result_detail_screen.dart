import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/router.dart';
import '../../domain/services/saved_result_report.dart';
import 'saved_report_export_button.dart';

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
        _warnings(context),
        const SizedBox(height: 16),
        const Text('Saved fields only. Sensor timing, frame counts and measurement method were not stored. These are experimental estimates, not certified measurements.'),
        const SizedBox(height: 16),
        const Text('Copy a JSON report to the system clipboard. The source URI and video bytes are omitted; saved warning text is included. Your clipboard may be shared by your device.'),
        OutlinedButton.icon(
          onPressed: () => _copyReport(context),
          icon: const Icon(Icons.copy),
          label: const Text('Copy JSON report'),
        ),
        const SizedBox(height: 16),
        SavedReportExportButton(report: report),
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

  Widget _warnings(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Saved warnings', style: Theme.of(context).textTheme.titleMedium),
      if (report.warnings.isEmpty) const Text('No saved warnings.'),
      for (final warning in report.warnings)
        ListTile(leading: const Icon(Icons.warning_amber), title: Text(warning)),
    ],
  );

  String _value(double? value, String unit) =>
      value == null ? 'Unavailable' : '${value.toStringAsFixed(2)} $unit';

  Future<void> _copyReport(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: report.toJson()));
      if (context.mounted) _notify(context, 'JSON report copied.');
    } catch (_) {
      if (context.mounted) _notify(context, 'Could not copy report. Try again.');
    }
  }

  void _notify(BuildContext context, String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
