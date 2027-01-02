import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../core/storage/storage_providers.dart';
import '../../domain/entities/delivery_result_record.dart';
import '../../domain/entities/history_page.dart';
import '../../domain/services/saved_result_report.dart';
import 'history_page_view.dart';
import 'live_guide_history_screen.dart';
import 'saved_result_detail_screen.dart';

final historyProvider = StreamProvider.autoDispose
    .family<HistoryPage, HistoryCursor?>((ref, before) {
      return ref.watch(appDatabaseProvider).watchResultPage(before: before);
    });

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Previous results')),
    body: Column(
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.speed),
          label: const Text('Live results'),
          onPressed: () => _openLiveHistory(context),
        ),
        const Text('Saved analysis results'),
        Expanded(child: HistoryPageView<DeliveryResultRecord>(
          watchPage: (ref, before) => ref.watch(historyProvider(before)),
          refreshPage: (ref, before) => ref.invalidate(historyProvider(before)),
          itemBuilder: (_, record) => _HistoryResultTile(record: record),
        )),
      ],
    ),
  );

  void _openLiveHistory(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const LiveGuideHistoryScreen(),
    ));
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
