import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';

import '../fixtures/preview_fixture.dart';

Duration _us(int n) => Duration(microseconds: n);

NativePresentationTime _time(List<int> pair, int micros) =>
    NativePresentationTime.parse(pair, _us(micros))!;

void main() {
  test('equivalent rationals compare equally without losing the original pair', () {
    final first = _time([1, 30], 33333);
    final equivalent = _time([10, 300], 33333);
    expect(first, equivalent);
    expect(first.hashCode, equivalent.hashCode);
    expect(equivalent.toPayload(), [10, 300]);
    expect(first, isNot(_time([33333, 1000000], 33333)));
    expect(_time([1, 2000000], 1).matchesRounded(_us(0)), isFalse);
  });

  test('rounding validation handles large Int64 values without multiplication overflow', () {
    final time = _time([9000000000000000000, 1000000], 9000000000000000000);
    expect(time.toPayload(), [9000000000000000000, 1000000]);
    expect(time.matchesRounded(_us(9000000000000000001)), isFalse);
  });

  test('relative rational time subtracts before converting to double', () {
    final start = _time([9000000000000000000, 1000000], 9000000000000000000);
    final next = _time([9000000000000000001, 1000000], 9000000000000000001);
    expect(next.secondsSince(start), closeTo(0.000001, 1e-18));
    expect(start.secondsSince(next), closeTo(-0.000001, 1e-18));
    expect(start.secondsSince(start), 0);
  });

  test('mixed timescales preserve exact elapsed presentation values', () {
    final start = _time([1, 30], 33333);
    final end = _time([4, 60], 66667);
    expect(end.secondsSince(start), closeTo(1 / 30, 1e-15));
    expect(_time([2, 60], 33333).secondsSince(start), 0);
  });

  test('exact gap bound distinguishes sub-microsecond differences at the limit', () {
    const limit = Duration(milliseconds: 100);
    final start = _time([8000, 1000000], 8000);
    final under = _time([539999, 5000000], 108000);
    final exact = _time([108000, 1000000], 108000);
    final over = _time([540001, 5000000], 108000);
    expect(under.isWithinGapSince(start, limit), isTrue);
    expect(exact.isWithinGapSince(start, limit), isTrue);
    expect(over.isWithinGapSince(start, limit), isFalse);
    expect(start.isWithinGapSince(start, limit), isFalse);
    expect(start.isWithinGapSince(exact, limit), isFalse);
    expect(exact.isWithinGapSince(start, Duration.zero), isFalse);
  });

  test('exact positive lower bound rejects a rational just below a rounded limit', () {
    const minimum = Duration(milliseconds: 30);
    final start = _time([1273333333, 2000000000], 636667);
    final under = _time([1333333331, 1999999997], 666667);
    expect(under.secondsSince(start), 0.03);
    expect(under.isAtLeastGapSince(start, minimum), isFalse);
    final exact = _time([666667, 1000000], 666667);
    final origin = _time([636667, 1000000], 636667);
    expect(exact.isAtLeastGapSince(origin, minimum), isTrue);
    expect(origin.isAtLeastGapSince(exact, Duration.zero), isFalse);
    expect(origin.isAtLeastGapSince(origin, Duration.zero), isFalse);
    expect(exact.isAtLeastGapSince(origin, const Duration(microseconds: -1)), isFalse);
  });

  test('adjacent gap ratio rejects mixed-scale values just outside both bounds', () {
    final a = _time([546666667, 2000000000], 273333);
    final b = _time([586666667, 2000000000], 293333);
    final c = _time([666666666, 1999999997], 333333);
    expect(c.secondsSince(b) / b.secondsSince(a), 2);
    expect(c.boundedAdjacentGapRatio(a, b, maximumFactor: 2), isNull);
    final x = _time([1333333331, 1999999997], 666667);
    final y = _time([1413333333, 2000000000], 706667);
    final z = _time([1453333333, 2000000000], 726667);
    expect(z.secondsSince(y) / y.secondsSince(x), 0.5);
    expect(z.boundedAdjacentGapRatio(x, y, maximumFactor: 2), isNull);
  });

  test('adjacent gap ratio includes both exact bounds and rejects invalid intervals', () {
    final a = _time([1, 30], 33333);
    final b = _time([2, 30], 66667);
    final c = _time([4, 30], 133333);
    final d = _time([5, 30], 166667);
    expect(c.boundedAdjacentGapRatio(a, b, maximumFactor: 2), 2);
    expect(d.boundedAdjacentGapRatio(b, c, maximumFactor: 2), 0.5);
    expect(c.boundedAdjacentGapRatio(a, b, maximumFactor: 1), isNull);
    expect(c.boundedAdjacentGapRatio(a, b, maximumFactor: 0), isNull);
    expect(c.boundedAdjacentGapRatio(b, b, maximumFactor: 2), isNull);
    expect(b.boundedAdjacentGapRatio(a, c, maximumFactor: 2), isNull);
  });

  test('exact gap bound also works at large native Int64 values', () {
    final start = _time([9000000000000000000, 1000000], 9000000000000000000);
    final next = _time([9000000000000000001, 1000000], 9000000000000000001);
    expect(next.isWithinGapSince(start, _us(1)), isTrue);
    expect(next.isWithinGapSince(start, _us(0)), isFalse);
  });

  test('index gap refuses missing rational evidence or nonindexed endpoint', () {
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [8000, 108000],
      'nativeTimes': [[8000, 1000000], [540001, 5000000]],
    }, duration: _us(200000));
    final legacy = VideoTimestampIndex.fromMap({
      'timestampsUs': [8000, 108000],
    }, duration: _us(200000));
    expect(index.hasBoundedNativeGap(_us(8000), _us(108000), _us(100000)), isFalse);
    expect(index.hasBoundedNativeGap(_us(8000), _us(108000), _us(100001)), isTrue);
    expect(index.hasBoundedNativeGap(_us(8001), _us(108000), _us(100001)), isFalse);
    expect(legacy.hasBoundedNativeGap(_us(8000), _us(108000), _us(100001)), isFalse);
  });

  test('rejects invalid or inconsistent rational timestamp payloads', () {
    for (final raw in [[], [1], [1, 0], [-1, 30], [1, 30.0], [1, 0x80000000], [1, 2]]) {
      expect(() => NativePresentationTime.parse(raw, _us(33333)), throwsFormatException);
    }
    expect(NativePresentationTime.parse(null, _us(33333)), isNull);
  });

  test('index compares actual rational instead of rounded time alone', () {
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [33333, 66667], 'nativeTimes': [[1, 30], [2, 30]],
    }, duration: _us(100000));
    expect(index.nativeTimeAt(_us(33333))!.toPayload(), [1, 30]);
    expect(index.matchesCandidate(_us(33333), _time([2, 60], 33333)), isTrue);
    expect(index.matchesCandidate(_us(33333), _time([33333, 1000000], 33333)), isFalse);
    expect(index.matchesCandidate(_us(33333), null), isFalse);
    expect(index.nativeTimeAt(_us(1)), isNull);
  });

  test('index refuses partial and contradictory raw time lists', () {
    for (final nativeTimes in [[], [null], [[1, 60]], [[1, 30], [2, 30]]]) {
      expect(() => VideoTimestampIndex.fromMap({
        'timestampsUs': [33333], 'nativeTimes': nativeTimes,
      }, duration: _us(100000)), throwsFormatException);
    }
  });

  test('same image and rounded time do not hide distinct native times', () {
    final first = previewFixture(actualTimestampUs: 33333, nativeTime: [1, 30]);
    final second = previewFixture(actualTimestampUs: 33333, nativeTime: [33333, 1000000]);
    expect(first.identity.pngSha256, second.identity.pngSha256);
    expect(first.identity, isNot(second.identity));
    expect(first.identity.hasSameRaster(second.identity), isTrue);
  });
}
