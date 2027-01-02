import 'package:flutter/material.dart';

import '../../core/platform/saved_result_file_exporter.dart';
import '../../domain/services/json_result_report.dart';

class SavedReportExportButton extends StatefulWidget {
  const SavedReportExportButton({super.key, required this.report});

  final JsonResultReport report;

  @override
  State<SavedReportExportButton> createState() => _SavedReportExportButtonState();
}

class _SavedReportExportButtonState extends State<SavedReportExportButton>
    with AutomaticKeepAliveClientMixin<SavedReportExportButton> {
  @override
  bool get wantKeepAlive => _busy;

  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!SavedResultFileExporter.isSupported) {
      return const Text('File export is not available on this platform yet.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Save the same JSON report using the system document picker. Choose a local destination; your device or selected provider may sync files.'),
        OutlinedButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_alt),
          label: Text(_busy ? 'Saving report…' : 'Save JSON file'),
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    _setBusy(true);
    try {
      final outcome = await const SavedResultFileExporter().save(widget.report);
      _notify(outcome == SavedReportExportOutcome.saved
          ? 'JSON report saved.' : 'File export cancelled.');
    } on FormatException {
      _notify('Report is too large to save. Try copying JSON instead.');
    } catch (_) {
      _notify('Could not save report. The file may be incomplete.');
    } finally {
      if (mounted) _setBusy(false);
    }
  }

  void _setBusy(bool busy) {
    setState(() => _busy = busy);
    updateKeepAlive();
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
