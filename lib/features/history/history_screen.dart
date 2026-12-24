import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../core/storage/storage_providers.dart';
import '../../domain/entities/delivery_result_record.dart';
import '../../domain/entities/history_page.dart';
import '../../domain/services/saved_result_report.dart';
import 'saved_result_detail_screen.dart';

final historyProvider = StreamProvider.autoDispose
    .family<HistoryPage, HistoryCursor?>((ref, before) {
      return ref.watch(appDatabaseProvider).watchResultPage(before: before);
    });

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final List<HistoryCursor?> _pageStarts = [null];

  @override
  Widget build(BuildContext context) {
    final provider = historyProvider(_pageStarts.last);
    final history = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(title: const Text('Previous results')),
      body: Column(
        children: [
          Expanded(child: _pageContent(history, () => ref.invalidate(provider))),
          _HistoryPageControls(
            page: _pageStarts.length,
            onPrevious: _pageStarts.length == 1 ? null : _previousPage,
            onNext: _nextAction(history.asData?.value.nextCursor),
          ),
        ],
      ),
    );
  }

  Widget _pageContent(AsyncValue<HistoryPage> history, VoidCallback retry) {
    return history.when(
      data: (page) => _HistoryResults(
        key: ValueKey(_pageStarts.last),
        records: page.records,
      ),
      error: (_, _) => Center(child: OutlinedButton(
        onPressed: retry,
        child: const Text('Could not load history. Retry'),
      )),
      loading: () => const Center(child: CircularProgressIndicator()),
    );
  }

  void _previousPage() {
    if (_pageStarts.length > 1) setState(() => _pageStarts.removeLast());
  }

  VoidCallback? _nextAction(HistoryCursor? cursor) {
    if (cursor == null) return null;
    final current = _pageStarts.last;
    return () {
      if (_pageStarts.last != current) return;
      setState(() => _pageStarts.add(cursor));
    };
  }
}

class _HistoryPageControls extends StatelessWidget {
  const _HistoryPageControls({
    required this.page,
    required this.onPrevious,
    required this.onNext,
  });

  final int page;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          TextButton(onPressed: onPrevious, child: const Text('Previous')),
          Text('Page $page'),
          TextButton(onPressed: onNext, child: const Text('Next')),
        ],
      ),
    );
  }
}

class _HistoryResults extends StatelessWidget {
  const _HistoryResults({super.key, required this.records});

  final List<DeliveryResultRecord> records;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const Center(child: Text('No results on this page.'));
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
