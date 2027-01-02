import 'native_presentation_time.dart';

/// Bounded, ordered compressed-sample presentation candidates.
///
/// These are not decoded frame identities. A candidate must be retrieved and
/// checked against the actual native preview timestamp before annotation.
class VideoTimestampIndex {
  VideoTimestampIndex._(this.timestamps, this._nativeTimes);

  static const maxSamples = 12000;
  final List<Duration> timestamps;
  final List<NativePresentationTime>? _nativeTimes;

  factory VideoTimestampIndex.fromMap(
    Map<Object?, Object?> map, {
    required Duration duration,
  }) {
    final values = map['timestampsUs'];
    if (values is! List<Object?> ||
        values.isEmpty ||
        values.length > maxSamples ||
        duration <= Duration.zero) {
      throw const FormatException('Invalid sample timestamp index.');
    }
    final times = List<Duration>.unmodifiable(_parse(values, duration.inMicroseconds));
    return VideoTimestampIndex._(times, _parseNativeTimes(map['nativeTimes'], times));
  }

  static List<NativePresentationTime>? _parseNativeTimes(Object? raw, List<Duration> times) {
    if (raw == null) return null;
    if (raw is! List<Object?> || raw.length != times.length) {
      throw const FormatException('Invalid native timestamp list.');
    }
    return List.unmodifiable(List.generate(times.length, (i) {
      final time = NativePresentationTime.parse(raw[i], times[i]);
      if (time == null) throw const FormatException('Missing native timestamp.');
      return time;
    }));
  }

  NativePresentationTime? nativeTimeAt(Duration time) {
    final index = _lowerBound(time);
    if (index >= timestamps.length || timestamps[index] != time) return null;
    return _nativeTimes?[index];
  }

  /// Requires both actual indexed rational values, not only navigation keys.
  bool hasBoundedNativeGap(Duration start, Duration end, Duration maximum) {
    final earlier = nativeTimeAt(start);
    final later = nativeTimeAt(end);
    return earlier != null && later != null && later.isWithinGapSince(earlier, maximum);
  }

  static List<Duration> _parse(List<Object?> values, int durationUs) {
    final times = <Duration>[];
    var previous = -1;
    for (final value in values) {
      if (value is! int || value <= previous || value >= durationUs) {
        throw const FormatException('Invalid or unordered sample timestamp.');
      }
      times.add(Duration(microseconds: value));
      previous = value;
    }
    return times;
  }

  bool matchesCandidate(Duration time, NativePresentationTime? nativeTime) =>
      contains(time) && nativeTimeAt(time) == nativeTime;

  bool contains(Duration time) {
    final index = _lowerBound(time);
    return index < timestamps.length && timestamps[index] == time;
  }

  /// Count candidate timestamps within the inclusive bounds, not decoded frames.
  int countBetween(Duration start, Duration end) {
    if (start > end) throw ArgumentError('Reversed timestamp range.');
    final first = _lowerBound(start);
    final last = _lowerBound(end);
    final includeEnd = last < timestamps.length && timestamps[last] == end;
    return last - first + (includeEnd ? 1 : 0);
  }

  Duration? previousBefore(Duration time) {
    final index = _lowerBound(time) - 1;
    return index < 0 ? null : timestamps[index];
  }

  Duration? nextAfter(Duration time) {
    var index = _lowerBound(time);
    if (index < timestamps.length && timestamps[index] == time) index++;
    return index < timestamps.length ? timestamps[index] : null;
  }

  int _lowerBound(Duration target) {
    var start = 0;
    var end = timestamps.length;
    while (start < end) {
      final middle = start + (end - start) ~/ 2;
      if (timestamps[middle] < target) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }
    return start;
  }
}
