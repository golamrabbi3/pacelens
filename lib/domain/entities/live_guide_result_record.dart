import 'frame_timing.dart';
import 'history_page.dart';
import 'live_guide_measurement.dart';

/// The requested ID already belongs to a different immutable snapshot.
class LiveGuideResultConflict implements Exception {
  const LiveGuideResultConflict();
}

/// A live crossing has no video URI, source FPS, release speed or confidence.
class LiveGuideResultRecord {
  LiveGuideResultRecord({
    required this.id,
    required this.createdAt,
    required this.measurement,
    required List<String> warnings,
  }) : warnings = List.unmodifiable(warnings);

  /// Capture the existing preview-only limitations at completion, not save time.
  static LiveGuideResultRecord? completedPreview({
    required String id,
    required DateTime createdAt,
    required LiveGuideMeasurement? measurement,
  }) {
    if (measurement == null ||
        measurement.timingSource != FrameTimestampSource.previewArrival) {
      return null;
    }
    final record = LiveGuideResultRecord(
      id: id,
      createdAt: createdAt.toUtc(),
      measurement: measurement,
      warnings: const [
        'Preview arrival timing, not sensor timestamps.',
        'Motion centroid; object identity and physical accuracy are not verified.',
      ],
    );
    return record.isStructurallyValid ? record : null;
  }

  final String id;
  final DateTime createdAt;
  final LiveGuideMeasurement measurement;
  final List<String> warnings;

  bool get isStructurallyValid =>
      id.trim().isNotEmpty && id.length <= 128 &&
      measurement.isStructurallyValid &&
      warnings.length <= 32 && warnings.every((warning) => warning.length <= 1024);
}

class LiveGuideResultPage implements ResultHistoryPage<LiveGuideResultRecord> {
  LiveGuideResultPage.fromLookahead(List<LiveGuideResultRecord> rows)
    : records = List.unmodifiable(rows.take(historyPageSize)),
      hasMore = rows.length > historyPageSize;

  @override
  final List<LiveGuideResultRecord> records;
  final bool hasMore;

  @override
  HistoryCursor? get nextCursor {
    if (!hasMore) return null;
    final last = records.last;
    return (createdAt: last.createdAt, id: last.id);
  }
}
