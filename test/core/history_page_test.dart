import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/storage/app_database.dart';
import 'package:pacelens/domain/entities/history_page.dart';

import '../fixtures/saved_result_fixture.dart';
import '../fixtures/live_guide_result_fixture.dart';

String _id(int index) => index.toString().padLeft(3, '0');

Future<void> _seed(AppDatabase database, int count) async {
  for (var i = 0; i < count; i++) {
    await database.saveResult(savedResult(id: _id(i)));
  }
}

Future<List<String>> _indexNames(AppDatabase database) async {
  final rows = await database.customSelect(
    "PRAGMA index_list('delivery_results')",
  ).get();
  return rows.map((row) => row.read<String>('name')).toList();
}

NativeDatabase _legacyDatabase(int version) => NativeDatabase.memory(setup: (db) {
  db.execute('''
    CREATE TABLE delivery_results (
      id TEXT NOT NULL PRIMARY KEY, created_at INTEGER NOT NULL,
      video_uri TEXT NOT NULL, source_fps REAL NOT NULL,
      calibration_distance_metres REAL NOT NULL, release_speed_kph REAL,
      average_speed_kph REAL, confidence TEXT NOT NULL,
      warnings_json TEXT NOT NULL
    );
  ''');
  db.execute('''
    INSERT INTO delivery_results VALUES (
      'original', 1760000000, 'file:///original.mp4', 120, 8, 128, 118,
      'medium', '["original warning"]'
    );
  ''');
  if (version == 2) {
    db.execute('CREATE INDEX delivery_results_history '
      'ON delivery_results (created_at DESC, id DESC)');
  }
  db.execute('PRAGMA user_version = $version');
});

void main() {
  late AppDatabase database;

  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  test('empty and exactly full pages have no continuation', () async {
    final empty = await database.watchResultPage().first;
    expect(empty.records, isEmpty);
    expect(empty.nextCursor, isNull);
    await _seed(database, historyPageSize);
    final full = await database.watchResultPage().first;
    expect(full.records, hasLength(historyPageSize));
    expect(full.nextCursor, isNull);
    expect(() => full.records.clear(), throwsUnsupportedError);
    expect(await _indexNames(database), contains('delivery_results_history'));
  });

  test('same-second rows use descending id with no overlap or omission', () async {
    await _seed(database, historyPageSize + 2);
    final first = await database.watchResultPage().first;
    expect(first.records.map((row) => row.id), List.generate(50, (i) => _id(51 - i)));
    expect(first.nextCursor?.id, '002');
    final second = await database.watchResultPage(before: first.nextCursor).first;
    expect(second.records.map((row) => row.id), ['001', '000']);
    expect(second.nextCursor, isNull);
  });

  test('newer insertion does not move an existing older cursor', () async {
    await _seed(database, historyPageSize + 1);
    final first = await database.watchResultPage().first;
    await database.saveResult(savedResult(
      id: 'newer',
      createdAt: DateTime.utc(2026, 1, 3),
    ));
    final latest = await database.watchResultPage().first;
    expect(latest.records.first.id, 'newer');
    final older = await database.watchResultPage(before: first.nextCursor).first;
    expect(older.records.map((row) => row.id), ['000']);
  });

  test('active page updates after saving a newer result', () async {
    final updates = StreamIterator(database.watchResultPage());
    addTearDown(updates.cancel);
    expect(await updates.moveNext(), isTrue);
    expect(updates.current.records, isEmpty);
    final next = updates.moveNext();
    await database.saveResult(savedResult());
    expect(await next, isTrue);
    expect(updates.current.records.single.id, 'saved-fixture-id');
  });

  test('version-one migration preserves saved rows and adds index', () async {
    final legacy = AppDatabase(_legacyDatabase(1));
    addTearDown(legacy.close);
    final page = await legacy.watchResultPage().first;
    expect(page.records.single.id, 'original');
    expect(page.records.single.releaseSpeedKph, 128);
    expect(page.records.single.warnings, ['original warning']);
    expect(await _indexNames(legacy), contains('delivery_results_history'));
    final version = await legacy.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 3);
    expect((await legacy.liveGuideResults.loadPage()).records, isEmpty);
  });

  test('version-two migration preserves index and allows separate live result', () async {
    final legacy = AppDatabase(_legacyDatabase(2));
    addTearDown(legacy.close);
    await legacy.liveGuideResults.save(liveResult(id: 'original'));
    expect((await legacy.liveGuideResults.loadPage()).records.single.id, 'original');
    expect((await legacy.watchResultPage().first).records.single.releaseSpeedKph, 128);
    expect(await _indexNames(legacy), contains('delivery_results_history'));
    final version = await legacy.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 3);
  });
}
