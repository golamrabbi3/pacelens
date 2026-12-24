import 'delivery_result_record.dart';

typedef HistoryCursor = ({DateTime createdAt, String id});

const historyPageSize = 50;

/// A bounded, newest-first result page. The lookahead row is not displayed.
class HistoryPage {
  HistoryPage.fromLookahead(List<DeliveryResultRecord> rows)
    : records = List.unmodifiable(rows.take(historyPageSize)),
      hasMore = rows.length > historyPageSize;

  final List<DeliveryResultRecord> records;
  final bool hasMore;

  HistoryCursor? get nextCursor {
    if (!hasMore) return null;
    final last = records.last;
    return (createdAt: last.createdAt, id: last.id);
  }
}
