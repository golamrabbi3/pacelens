import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/services/json_result_report.dart';
import 'saved_report_export_button.dart';

/// Both actions serialize the supplied report only on explicit request.
class SavedReportActions extends StatelessWidget {
  const SavedReportActions({
    super.key,
    required this.report,
    this.description = 'Copy a JSON report to the system clipboard. The source URI '
        'field and video bytes are omitted; saved warning text is included. '
        'Your clipboard may be shared by your device.',
  });

  final JsonResultReport report;
  final String description;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(description),
      OutlinedButton.icon(
        onPressed: () => _copyReport(context),
        icon: const Icon(Icons.copy),
        label: const Text('Copy JSON report'),
      ),
      const SizedBox(height: 16),
      SavedReportExportButton(report: report),
    ],
  );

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
