/// Camera2 capture-result metadata, not guaranteed encoded-frame cadence.
/// Nanoseconds are preserved without rounding to preview arrival time.
class NativeCaptureCadence {
  const NativeCaptureCadence._({
    required this.resultCount,
    required this.validTimestampCount,
    required this.frameDiscontinuities,
    required this.nonIncreasingTimestamps,
    required this.failedCaptures,
    required this.lostBuffers,
    required this.abortedSequences,
    required this.adjacentIntervals,
    required this.minimumIntervalNs,
    required this.maximumIntervalNs,
    required this.continuousElapsedNs,
  });

  final int resultCount;
  final int validTimestampCount;
  final int frameDiscontinuities;
  final int nonIncreasingTimestamps;
  final int failedCaptures;
  final int lostBuffers;
  final int abortedSequences;
  final int adjacentIntervals;
  final int? minimumIntervalNs;
  final int? maximumIntervalNs;
  final int? continuousElapsedNs;

  int get missingOrInvalidTimestampCount => resultCount - validTimestampCount;

  /// Only available for a continuous, fault-free observed result sequence.
  double? get observedResultFps => continuousElapsedNs == null
      ? null : adjacentIntervals * 1000000000.0 / continuousElapsedNs!;

  factory NativeCaptureCadence.fromMap(Map<Object?, Object?> map) {
    if (map['source'] != 'camera2CaptureResult') {
      throw const FormatException('Unknown capture cadence source.');
    }
    final cadence = _parse(map);
    if (!cadence._isValid) throw const FormatException('Invalid capture cadence.');
    return cadence;
  }

  static NativeCaptureCadence _parse(Map<Object?, Object?> map) =>
      NativeCaptureCadence._(
        resultCount: _count(map, 'resultCount'),
        validTimestampCount: _count(map, 'validTimestampCount'),
        frameDiscontinuities: _count(map, 'frameDiscontinuities'),
        nonIncreasingTimestamps: _count(map, 'nonIncreasingTimestamps'),
        failedCaptures: _count(map, 'failedCaptures'),
        lostBuffers: _count(map, 'lostBuffers'),
        abortedSequences: _count(map, 'abortedSequences'),
        adjacentIntervals: _count(map, 'adjacentIntervals'),
        minimumIntervalNs: _optionalPositive(map, 'minimumIntervalNs'),
        maximumIntervalNs: _optionalPositive(map, 'maximumIntervalNs'),
        continuousElapsedNs: _optionalPositive(map, 'continuousElapsedNs'),
      );

  bool get _isValid =>
      validTimestampCount <= resultCount &&
      frameDiscontinuities <= resultCount &&
      _validPairCounts &&
      _validIntervalBounds && _validElapsed;

  bool get _validPairCounts {
    if (validTimestampCount == 0) {
      return adjacentIntervals == 0 && nonIncreasingTimestamps == 0;
    }
    return adjacentIntervals < validTimestampCount &&
        nonIncreasingTimestamps < validTimestampCount - adjacentIntervals;
  }

  bool get _validIntervalBounds {
    if (adjacentIntervals == 0) {
      return minimumIntervalNs == null && maximumIntervalNs == null;
    }
    return minimumIntervalNs != null && maximumIntervalNs != null &&
        minimumIntervalNs! <= maximumIntervalNs! &&
        (adjacentIntervals != 1 || minimumIntervalNs == maximumIntervalNs);
  }

  bool get _faultFree =>
      resultCount >= 2 && validTimestampCount == resultCount &&
      adjacentIntervals == resultCount - 1 &&
      frameDiscontinuities == 0 && nonIncreasingTimestamps == 0 &&
      failedCaptures == 0 && lostBuffers == 0 && abortedSequences == 0;

  bool get _validElapsed {
    final elapsed = continuousElapsedNs;
    if (elapsed == null) return !_faultFree;
    if (!_faultFree || minimumIntervalNs == null || maximumIntervalNs == null) {
      return false;
    }
    // Both extrema must have occurred, not merely enclose the average.
    final min = BigInt.from(minimumIntervalNs!);
    final max = BigInt.from(maximumIntervalNs!);
    final remaining = BigInt.from(adjacentIntervals - 1);
    final span = BigInt.from(elapsed);
    return span >= min * remaining + max &&
        span <= max * remaining + min;
  }

  static int _count(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is! int || value < 0) throw const FormatException('Invalid cadence count.');
    return value;
  }

  static int? _optionalPositive(Map<Object?, Object?> map, String key) {
    if (!map.containsKey(key)) throw const FormatException('Missing cadence interval.');
    final value = map[key];
    if (value == null) return null;
    if (value is! int || value <= 0) throw const FormatException('Invalid cadence interval.');
    return value;
  }
}
