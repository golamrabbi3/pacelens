import 'delivery_result_record.dart';

typedef HistoryCursor = ({DateTime createdAt, String id});

const historyPageSize = 50;

/// Common read-only contract for independently stored history types.
abstract interface class ResultHistoryPage<T> {
  List<T> get records;
  HistoryCursor? get nextCursor;
}

/// A bounded, newest-first result page. The lookahead row is not displayed.
class HistoryPage implements ResultHistoryPage<DeliveryResultRecord> {
  HistoryPage.fromLookahead(List<DeliveryResultRecord> rows)
    : records = List.unmodifiable(rows.take(historyPageSize)),
      hasMore = rows.length > historyPageSize;

  @override
  final List<DeliveryResultRecord> records;
  final bool hasMore;

  @override
  HistoryCursor? get nextCursor {
    if (!hasMore) return null;
    final last = records.last;
    return (createdAt: last.createdAt, id: last.id);
  }
}
