import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/entities/frame_timing.dart';
import '../../domain/entities/history_page.dart';
import '../../domain/entities/live_guide_measurement.dart';
import '../../domain/entities/live_guide_result_record.dart';

/// Separate explicitly migrated SQL table, in the existing Drift database.
/// Load pages on demand; no generated-table stream invalidation is asserted.
class LiveGuideResultStore {
  const LiveGuideResultStore(this._database);

  final DatabaseConnectionUser _database;

  static const createTableSql = '''
    CREATE TABLE IF NOT EXISTS live_guide_results (
      id TEXT NOT NULL PRIMARY KEY CHECK(length(id) BETWEEN 1 AND 128),
      created_at_us INTEGER NOT NULL,
      distance_metres REAL NOT NULL CHECK(distance_metres > 0),
      elapsed_us INTEGER NOT NULL CHECK(elapsed_us > 0),
      speed_kph REAL NOT NULL CHECK(speed_kph > 0),
      direction TEXT NOT NULL CHECK(direction IN ('leftToRight','rightToLeft')),
      timing_source TEXT NOT NULL CHECK(timing_source IN
        ('unknown','previewArrival','sensorCapture','videoPresentation')),
      observation_count INTEGER NOT NULL CHECK(observation_count >= 3),
      max_gap_us INTEGER NOT NULL,
      entry_bracket_us INTEGER NOT NULL CHECK(entry_bracket_us > 0),
      exit_bracket_us INTEGER NOT NULL CHECK(exit_bracket_us > 0),
      peak_coverage REAL NOT NULL CHECK(peak_coverage BETWEEN 0 AND 1),
      warnings_json TEXT NOT NULL,
      CHECK(max_gap_us >= entry_bracket_us AND max_gap_us >= exit_bracket_us)
    )
  ''';

  static const createIndexSql = '''
    CREATE INDEX IF NOT EXISTS live_guide_results_history
    ON live_guide_results (created_at_us DESC, id DESC)
  ''';

  static const _insertSql = '''
    INSERT INTO live_guide_results (
      id, created_at_us, distance_metres, elapsed_us, speed_kph,
      direction, timing_source, observation_count, max_gap_us,
      entry_bracket_us, exit_bracket_us, peak_coverage, warnings_json
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO NOTHING
  ''';

  static Future<void> createSchema(DatabaseConnectionUser database) async {
    await database.customStatement(createTableSql);
    await database.customStatement(createIndexSql);
  }

  /// First successful write wins. Only an identical retry is acknowledged.
  Future<void> save(LiveGuideResultRecord record) async {
    if (!record.isStructurallyValid) {
      throw ArgumentError('Invalid live guide result.');
    }
    await _database.transaction(() async {
      final arguments = _arguments(record);
      await _database.customStatement(_insertSql, arguments);
      final stored = await _storedRecord(record.id);
      if (!_samePayload(arguments, _arguments(stored))) {
        throw const LiveGuideResultConflict();
      }
    });
  }

  Future<LiveGuideResultRecord> _storedRecord(String id) async {
    final row = await _database.customSelect(
      'SELECT * FROM live_guide_results WHERE id = ?',
      variables: [Variable<String>(id)],
    ).getSingle();
    return _record(row);
  }

  bool _samePayload(List<Object> requested, List<Object> stored) {
    if (requested.length != stored.length) return false;
    for (var i = 0; i < requested.length; i++) {
      if (requested[i] != stored[i]) return false;
    }
    return true;
  }

  List<Object> _arguments(LiveGuideResultRecord record) {
    final m = record.measurement;
    return [
      record.id, record.createdAt.microsecondsSinceEpoch,
      m.distanceMetres, m.elapsed.inMicroseconds,
      m.speedKph, m.direction.name, m.timingSource.name,
      m.observationCount, m.maximumObservationGap.inMicroseconds,
      m.entryBracket.inMicroseconds, m.exitBracket.inMicroseconds,
      m.peakCoverage, jsonEncode(record.warnings),
    ];
  }

  Future<LiveGuideResultPage> loadPage({HistoryCursor? before}) async {
    final rows = await _query(before).get();
    return LiveGuideResultPage.fromLookahead(rows.map(_record).toList());
  }

  Selectable<QueryRow> _query(HistoryCursor? before) {
    final boundary = before == null ? '' : 'WHERE (created_at_us, id) < (?, ?) ';
    return _database.customSelect(
      'SELECT * FROM live_guide_results $boundary'
      'ORDER BY created_at_us DESC, id DESC LIMIT ?',
      variables: [
        if (before != null) ...[
          Variable<int>(before.createdAt.microsecondsSinceEpoch),
          Variable<String>(before.id),
        ],
        Variable<int>(historyPageSize + 1),
      ],
    );
  }

  LiveGuideResultRecord _record(QueryRow row) {
    final record = LiveGuideResultRecord(
      id: row.read<String>('id'),
      createdAt: DateTime.fromMicrosecondsSinceEpoch(
        row.read<int>('created_at_us'), isUtc: true),
      measurement: _measurement(row),
      warnings: (jsonDecode(row.read<String>('warnings_json')) as List<dynamic>).cast<String>(),
    );
    if (!record.isStructurallyValid) throw const FormatException('Invalid stored live result.');
    return record;
  }

  LiveGuideMeasurement _measurement(QueryRow row) => LiveGuideMeasurement(
    distanceMetres: row.read<double>('distance_metres'),
    elapsed: _duration(row, 'elapsed_us'),
    speedKph: row.read<double>('speed_kph'),
    direction: LiveSpeedDirection.values.byName(row.read<String>('direction')),
    timingSource: FrameTimestampSource.values.byName(row.read<String>('timing_source')),
    observationCount: row.read<int>('observation_count'),
    maximumObservationGap: _duration(row, 'max_gap_us'),
    entryBracket: _duration(row, 'entry_bracket_us'),
    exitBracket: _duration(row, 'exit_bracket_us'),
    peakCoverage: row.read<double>('peak_coverage'),
  );

  Duration _duration(QueryRow row, String column) =>
      Duration(microseconds: row.read<int>(column));
}
