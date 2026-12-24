import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/history_page.dart';

/// Shared cursor navigation and bounded list for either history store.
/// Each mounted view retains only its current page and prior cursor metadata.
class HistoryPageView<T> extends ConsumerStatefulWidget {
  const HistoryPageView({
    super.key,
    required this.watchPage,
    required this.refreshPage,
    required this.itemBuilder,
  });

  final AsyncValue<ResultHistoryPage<T>> Function(WidgetRef, HistoryCursor?) watchPage;
  final void Function(WidgetRef, HistoryCursor?) refreshPage;
  final Widget Function(BuildContext, T) itemBuilder;

  @override
  ConsumerState<HistoryPageView<T>> createState() => _HistoryPageViewState<T>();
}

class _HistoryPageViewState<T> extends ConsumerState<HistoryPageView<T>> {
  final List<HistoryCursor?> _pageStarts = [null];

  @override
  Widget build(BuildContext context) {
    final history = widget.watchPage(ref, _pageStarts.last);
    return Column(
      children: [
        TextButton.icon(
          onPressed: history.isLoading ? null : _refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh page'),
        ),
        Expanded(child: _pageContent(history)),
        _HistoryPageControls(
          page: _pageStarts.length,
          onPrevious: _pageStarts.length == 1 ? null : _previousPage,
          onNext: history.isLoading ? null : _nextAction(history.asData?.value.nextCursor),
        ),
      ],
    );
  }

  Widget _pageContent(AsyncValue<ResultHistoryPage<T>> history) => history.when(
    skipLoadingOnRefresh: false,
    skipLoadingOnReload: false,
    data: (page) => _HistoryResults<T>(
      key: ValueKey(_pageStarts.last),
      records: page.records,
      itemBuilder: widget.itemBuilder,
    ),
    error: (_, _) => Center(child: OutlinedButton(
      onPressed: _refresh,
      child: const Text('Could not load history. Retry'),
    )),
    loading: () => const Center(child: CircularProgressIndicator()),
  );

  void _refresh() => widget.refreshPage(ref, _pageStarts.last);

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
  Widget build(BuildContext context) => SafeArea(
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

class _HistoryResults<T> extends StatelessWidget {
  const _HistoryResults({
    super.key,
    required this.records,
    required this.itemBuilder,
  });

  final List<T> records;
  final Widget Function(BuildContext, T) itemBuilder;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const Center(child: Text('No results on this page.'));
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemBuilder: (context, index) => itemBuilder(context, records[index]),
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemCount: records.length,
    );
  }
}
