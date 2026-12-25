import 'package:flutter/material.dart';

import '../../domain/entities/live_guide_result_record.dart';
import '../../domain/services/live_guide_result_report.dart';
import '../recording/live_guide_evidence_card.dart';
import 'saved_report_actions.dart';
import 'saved_warnings.dart';

class LiveGuideResultDetailScreen extends StatelessWidget {
  const LiveGuideResultDetailScreen({super.key, required this.record});

  final LiveGuideResultRecord record;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Saved live result')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _summary(),
        LiveGuideEvidenceCard(measurement: record.measurement),
        SavedWarnings(warnings: record.warnings),
        const Text('Experimental guide-crossing estimate. Object identity and '
          'physical accuracy are not verified. No video was stored.'),
        const SizedBox(height: 16),
        SavedReportActions(report: LiveGuideResultReport(record)),
      ],
    ),
  );

  Widget _summary() => Card(
    child: Column(
      children: [
        ListTile(
          title: const Text('Experimental crossing speed'),
          subtitle: Text('${record.measurement.speedKph.toStringAsFixed(2)} km/h'),
        ),
        ListTile(
          title: const Text('Interpolated crossing duration'),
          subtitle: Text('${(record.measurement.elapsed.inMicroseconds / 1000).toStringAsFixed(2)} ms'),
        ),
        ListTile(
          title: const Text('Completed at (local time)'),
          subtitle: Text(record.createdAt.toLocal().toString()),
        ),
      ],
    ),
  );
}
