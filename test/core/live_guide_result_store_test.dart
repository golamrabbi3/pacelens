import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/storage/app_database.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/live_guide_measurement.dart';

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

  test('retry does not overwrite a previously saved result', () async {
    await database.liveGuideResults.save(liveResult());
    await database.liveGuideResults.save(liveResult(warnings: ['changed']));
    final records = (await database.liveGuideResults.loadPage()).records;
    expect(records.single.warnings, ['Preview arrival only.']);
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
