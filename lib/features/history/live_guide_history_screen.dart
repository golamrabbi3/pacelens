import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/storage_providers.dart';
import '../../domain/entities/history_page.dart';
import '../../domain/entities/live_guide_result_record.dart';
import '../measurement/live_guide_labels.dart';
import 'history_page_view.dart';
import 'live_guide_result_detail_screen.dart';

final liveGuideHistoryProvider = FutureProvider.autoDispose
    .family<LiveGuideResultPage, HistoryCursor?>((ref, before) {
      return ref.watch(appDatabaseProvider).liveGuideResults.loadPage(before: before);
    });

class LiveGuideHistoryScreen extends StatelessWidget {
  const LiveGuideHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Live results')),
    body: HistoryPageView<LiveGuideResultRecord>(
      watchPage: (ref, before) => ref.watch(liveGuideHistoryProvider(before)),
      refreshPage: (ref, before) => ref.invalidate(liveGuideHistoryProvider(before)),
      itemBuilder: (_, record) => _LiveGuideTile(record: record),
    ),
  );
}

class _LiveGuideTile extends StatelessWidget {
  const _LiveGuideTile({required this.record});

  final LiveGuideResultRecord record;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.speed),
      title: Text('${record.measurement.speedKph.toStringAsFixed(1)} km/h (experimental)'),
      subtitle: Text('${record.createdAt.toLocal()}\n'
        '${liveGuideTimingLabel(record.measurement.timingSource)}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _open(context),
    ),
  );

  void _open(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LiveGuideResultDetailScreen(record: record),
    ));
  }
}
