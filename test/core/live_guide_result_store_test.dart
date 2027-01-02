import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/storage/app_database.dart';
import 'package:pacelens/core/storage/live_guide_result_store.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/live_guide_measurement.dart';
import 'package:pacelens/domain/entities/live_guide_result_record.dart';

import '../fixtures/live_guide_result_fixture.dart';
import '../fixtures/saved_result_fixture.dart';

String _id(int index) => index.toString().padLeft(3, '0');

Future<void> _populate(AppDatabase database) async {
  for (var i = 0; i < 52; i++) {
    await database.liveGuideResults.save(liveResult(id: _id(i)));
  }
}

void _expectMeasurement(LiveGuideMeasurement actual, LiveGuideMeasurement expected) {
  expect(actual.distanceMetres, expected.distanceMetres);
  expect(actual.elapsed, expected.elapsed);
  expect(actual.speedKph, expected.speedKph);
  expect(actual.direction, expected.direction);
  expect(actual.timingSource, FrameTimestampSource.previewArrival);
  expect(actual.observationCount, expected.observationCount);
  expect(actual.maximumObservationGap, expected.maximumObservationGap);
  expect(actual.entryBracket, expected.entryBracket);
  expect(actual.exitBracket, expected.exitBracket);
  expect(actual.peakCoverage, expected.peakCoverage);
}

LiveGuideMeasurement _invalidMeasurement() => const LiveGuideMeasurement(
  distanceMetres: 4,
  elapsed: Duration(milliseconds: 100),
  speedKph: double.infinity,
  direction: LiveSpeedDirection.leftToRight,
  timingSource: FrameTimestampSource.previewArrival,
  observationCount: 4,
  maximumObservationGap: Duration(milliseconds: 20),
  entryBracket: Duration(milliseconds: 50),
  exitBracket: Duration(milliseconds: 50),
  peakCoverage: 0.02,
);

LiveGuideMeasurement _changedMeasurement(LiveGuideMeasurement m) => LiveGuideMeasurement(
  distanceMetres: m.distanceMetres,
  elapsed: m.elapsed,
  speedKph: m.speedKph,
  direction: m.direction,
  timingSource: m.timingSource,
  observationCount: m.observationCount,
  maximumObservationGap: m.maximumObservationGap,
  entryBracket: m.entryBracket,
  exitBracket: m.exitBracket,
  peakCoverage: 0.03,
);

Future<bool> _saveOutcome(LiveGuideResultStore store, LiveGuideResultRecord record) async {
  try {
    await store.save(record);
    return true;
  } on LiveGuideResultConflict {
    return false;
  }
}

void main() {
  late AppDatabase database;
  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  test('round trips real measurement fields and preserves legacy separation', () async {
    final live = liveResult(warnings: ['বাংলা', 'Preview arrival only.']);
    await database.saveResult(savedResult(id: live.id));
    await database.liveGuideResults.save(live);
    final actual = (await database.liveGuideResults.loadPage()).records.single;
    expect(actual.id, live.id);
    expect(actual.createdAt, live.createdAt);
    expect(actual.warnings, live.warnings);
    _expectMeasurement(actual.measurement, live.measurement);
    expect((await database.watchResultPage().first).records.single.id, live.id);
  });

  test('identical retry succeeds without a second row', () async {
    final store = database.liveGuideResults;
    await store.save(liveResult());
    await store.save(liveResult());
    expect((await store.loadPage()).records.single.warnings, ['Preview arrival only.']);
  });

  test('different snapshot with same ID fails without overwriting original', () async {
    final store = database.liveGuideResults;
    final original = liveResult();
    await store.save(original);
    for (final changed in [
      liveResult(warnings: ['changed']),
      liveResult(createdAt: original.createdAt.add(const Duration(microseconds: 1))),
      liveResult(measurement: _changedMeasurement(original.measurement)),
    ]) {
      await expectLater(store.save(changed), throwsA(isA<LiveGuideResultConflict>()));
    }
    final actual = (await store.loadPage()).records.single;
    expect(actual.warnings, original.warnings);
    expect(actual.createdAt, original.createdAt);
    _expectMeasurement(actual.measurement, original.measurement);
  });

  test('concurrent different snapshots acknowledge exactly the retained one', () async {
    final store = database.liveGuideResults;
    final records = [liveResult(warnings: ['first']), liveResult(warnings: ['second'])];
    final outcomes = await Future.wait(records.map((record) => _saveOutcome(store, record)));
    expect(outcomes.where((saved) => saved), hasLength(1));
    final stored = (await store.loadPage()).records.single;
    expect(stored.warnings, records[outcomes.indexOf(true)].warnings);
  });

  test('invalid identity and excessive warning data are refused', () async {
    final store = database.liveGuideResults;
    await expectLater(store.save(liveResult(id: ' ')), throwsArgumentError);
    await expectLater(store.save(liveResult(warnings: List.filled(33, 'x'))),
      throwsArgumentError);
    expect((await store.loadPage()).records, isEmpty);
  });

  test('nonfinite speed and inconsistent bracket metadata are rejected', () async {
    final store = database.liveGuideResults;
    await expectLater(store.save(liveResult(measurement: _invalidMeasurement())),
      throwsArgumentError);
    expect((await store.loadPage()).records, isEmpty);
  });

  test('contradictory speed cannot be saved or silently decoded from storage', () async {
    final store = database.liveGuideResults;
    await expectLater(store.save(liveResult(measurement: inconsistentLiveMeasurement())),
      throwsArgumentError);
    expect((await store.loadPage()).records, isEmpty);
    await store.save(liveResult());
    await database.customStatement('UPDATE live_guide_results SET speed_kph = 288');
    await expectLater(store.loadPage(), throwsFormatException);
  });

  test('bounded keyset pages preserve same-microsecond order', () async {
    await _populate(database);
    final first = await database.liveGuideResults.loadPage();
    expect(first.records.map((record) => record.id), List.generate(50, (i) => _id(51 - i)));
    expect(first.nextCursor?.id, '002');
    expect(() => first.records.clear(), throwsUnsupportedError);
    final older = await database.liveGuideResults.loadPage(before: first.nextCursor);
    expect(older.records.map((record) => record.id), ['001', '000']);
    expect(older.nextCursor, isNull);
  });
}
