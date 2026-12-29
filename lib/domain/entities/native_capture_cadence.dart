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
    required this.continuousResultOffsetsNs,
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
  final List<int>? continuousResultOffsetsNs;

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
        continuousResultOffsetsNs: _offsets(map['continuousResultOffsetsNs']),
      );

  bool get _isValid =>
      validTimestampCount <= resultCount &&
      frameDiscontinuities <= resultCount &&
      _validPairCounts &&
      _validIntervalBounds && _validElapsed && _validOffsets;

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

  bool get _validOffsets {
    final offsets = continuousResultOffsetsNs;
    if (offsets == null) return true;
    if (!_faultFree || offsets.length != resultCount ||
        offsets.first != 0 || offsets.last != continuousElapsedNs) return false;
    var minimum = offsets[1];
    var maximum = minimum;
    for (var i = 1; i < offsets.length; i++) {
      final gap = offsets[i] - offsets[i - 1];
      if (gap <= 0) return false;
      if (gap < minimum) minimum = gap;
      if (gap > maximum) maximum = gap;
    }
    return minimum == minimumIntervalNs && maximum == maximumIntervalNs;
  }

  static List<int>? _offsets(Object? raw) {
    if (raw == null) return null;
    if (raw is! List<Object?> || raw.length < 2 || raw.length > 2400 ||
        raw.any((value) => value is! int || value < 0)) {
      throw const FormatException('Invalid capture result offsets.');
    }
    return List<int>.unmodifiable(raw.cast<int>());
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
