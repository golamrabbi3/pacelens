import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/android_encoded_sample_inspection.dart';

import '../fixtures/android_encoded_sample_fixture.dart';

AndroidEncodedSampleInspection _parse(Map<String, Object?> changes) =>
    AndroidEncodedSampleInspection.fromMap(
      {...androidEncodedSampleMap, ...changes},
      duration: const Duration(microseconds: 33333),
    );

void main() {
  test('retains reordered and equal PTS without inventing cadence', () {
    final evidence = _parse({});
    expect(evidence.sampleCount, 3);
    expect(evidence.nonIncreasingTransitions, 1);
    expect(evidence.maximumPtsUs, 25000);
    expect(_parse({'maximumPtsUs': 0, 'nonIncreasingTransitions': 2})
        .maximumPtsUs, 0);
  });

  test('rejects invalid bounds and incompatible source', () {
    for (final change in <Map<String, Object?>>[
      {'source': 'sensor'}, {'sampleCount': 1}, {'sampleCount': 12001},
      {'sampleCount': 3.0}, {'minimumPtsUs': -1}, {'minimumPtsUs': 25001},
      {'maximumPtsUs': 33333}, {'nonIncreasingTransitions': -1},
      {'nonIncreasingTransitions': 3}, {'maximumPtsUs': 0},
      {'maximumPtsUs': 1, 'nonIncreasingTransitions': 0},
    ]) {
      expect(() => _parse(change), throwsFormatException, reason: '$change');
    }
  });
}
