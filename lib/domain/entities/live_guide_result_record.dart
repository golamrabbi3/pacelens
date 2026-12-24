import 'history_page.dart';
import 'live_guide_measurement.dart';

/// A live crossing has no video URI, source FPS, release speed or confidence.
class LiveGuideResultRecord {
  LiveGuideResultRecord({
    required this.id,
    required this.createdAt,
    required this.measurement,
    required List<String> warnings,
  }) : warnings = List.unmodifiable(warnings);

  final String id;
  final DateTime createdAt;
  final LiveGuideMeasurement measurement;
  final List<String> warnings;

  bool get isStructurallyValid =>
      id.trim().isNotEmpty && id.length <= 128 &&
      measurement.isStructurallyValid &&
      warnings.length <= 32 && warnings.every((warning) => warning.length <= 1024);
}

class LiveGuideResultPage {
  LiveGuideResultPage.fromLookahead(List<LiveGuideResultRecord> rows)
    : records = List.unmodifiable(rows.take(historyPageSize)),
      hasMore = rows.length > historyPageSize;

  final List<LiveGuideResultRecord> records;
  final bool hasMore;

  HistoryCursor? get nextCursor {
    if (!hasMore) return null;
    final last = records.last;
    return (createdAt: last.createdAt, id: last.id);
  }
}
