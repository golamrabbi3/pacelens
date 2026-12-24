import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../core/storage/storage_providers.dart';
import '../../domain/entities/delivery_result_record.dart';
import '../../domain/services/saved_result_report.dart';
import 'saved_result_detail_screen.dart';

final historyProvider = StreamProvider<List<DeliveryResultRecord>>((ref) {
  return ref.watch(appDatabaseProvider).watchResults();
});

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Previous results')),
      body: history.when(
        data: (records) => _HistoryResults(records: records),
        error: (_, _) => Center(child: OutlinedButton(
          onPressed: () => ref.invalidate(historyProvider),
          child: const Text('Could not load history. Retry'),
        )),
        loading: () => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _HistoryResults extends StatelessWidget {
  const _HistoryResults({required this.records});

  final List<DeliveryResultRecord> records;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const Center(child: Text('No saved results yet.'));
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemBuilder: (context, index) => _HistoryResultTile(record: records[index]),
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemCount: records.length,
    );
  }
}

class _HistoryResultTile extends StatelessWidget {
  const _HistoryResultTile({required this.record});

  final DeliveryResultRecord record;

  @override
  Widget build(BuildContext context) {
    final report = SavedResultReport(record);
    final speed = report.releaseSpeedKph;
    final fps = report.nominalFps;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.speed),
        title: Text(speed == null ? 'No saved speed' : '${speed.round()} km/h'),
        subtitle: Text('${record.createdAt.toLocal()} • ${confidenceLabel(record.confidence)} • '
          '${fps == null ? "FPS unavailable" : "${fps.toStringAsFixed(2)} nominal FPS"}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(context, report),
      ),
    );
  }

  void _open(BuildContext context, SavedResultReport report) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SavedResultDetailScreen(report: report),
    ));
  }
}
