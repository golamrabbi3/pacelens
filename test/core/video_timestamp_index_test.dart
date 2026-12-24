import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';

const _duration = Duration(microseconds: 100000);

VideoTimestampIndex _index(List<Object?> values) =>
    VideoTimestampIndex.fromMap({'timestampsUs': values}, duration: _duration);

Duration _us(int value) => Duration(microseconds: value);

// Declarative test registration.
void main() {
  test('preserves uneven native sample timing and strict neighbours', () {
    final index = _index([0, 8000, 24000, 32000]);
    expect(index.timestamps, [0, 8000, 24000, 32000].map(_us).toList());
    expect(index.previousBefore(_us(0)), isNull);
    expect(index.nextAfter(_us(32000)), isNull);
    expect(index.previousBefore(_us(24000)), _us(8000));
    expect(index.nextAfter(_us(24000)), _us(32000));
    expect(index.previousBefore(_us(12000)), _us(8000));
    expect(index.nextAfter(_us(12000)), _us(24000));
    expect(index.contains(_us(12000)), isFalse);
    expect(index.contains(_us(24000)), isTrue);
  });

  test('counts inclusive candidates with exact and in-between boundaries', () {
    final index = _index([0, 8000, 24000, 32000]);
    expect(index.countBetween(_us(0), _us(32000)), 4);
    expect(index.countBetween(_us(8000), _us(24000)), 2);
    expect(index.countBetween(_us(8001), _us(23999)), 0);
    expect(index.countBetween(_us(8001), _us(24000)), 1);
    expect(index.countBetween(_us(24000), _us(24000)), 1);
    expect(index.countBetween(_us(40000), _us(50000)), 0);
    expect(() => index.countBetween(_us(2), _us(1)), throwsArgumentError);
  });

  test('owns immutable validated timestamps', () {
    final values = <Object?>[0, 8000];
    final index = _index(values);
    values[0] = 1234;
    expect(index.timestamps.first, Duration.zero);
    expect(() => index.timestamps.clear(), throwsUnsupportedError);
  });

  test('rejects invalid, duplicate, unsorted, empty and out-of-range values', () {
    for (final values in <List<Object?>>[
      [], [-1], [null], [1.5], ['12'], [0, 0], [2, 1], [100000],
      List.generate(VideoTimestampIndex.maxSamples + 1, (index) => index),
    ]) {
      expect(() => _index(values), throwsFormatException);
    }
  });

  test('rejects missing index and unknown duration', () {
    expect(
      () => VideoTimestampIndex.fromMap({}, duration: _duration),
      throwsFormatException,
    );
    expect(
      () => VideoTimestampIndex.fromMap({'timestampsUs': [0]}, duration: Duration.zero),
      throwsFormatException,
    );
  });
}
