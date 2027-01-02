/// The rational presentation value returned by a native API, not the seek
/// target, frame index or physical capture time. Microseconds are only a UI key.
class NativePresentationTime {
  const NativePresentationTime._(this.value, this.timescale);

  final int value;
  final int timescale;

  static NativePresentationTime? parse(Object? raw, Duration rounded) {
    if (raw == null) return null;
    final time = fromPayload(raw);
    if (!time.matchesRounded(rounded)) throw const FormatException('Contradictory presentation time.');
    return time;
  }

  /// Parse an exact native pair when no separate rounded UI time exists.
  static NativePresentationTime fromPayload(Object? raw) {
    if (raw is! List<Object?> || raw.length != 2) {
      throw const FormatException('Invalid native presentation time.');
    }
    final value = raw[0];
    final scale = raw[1];
    if (value is! int || value < 0 || scale is! int || scale <= 0 || scale > 0x7fffffff) {
      throw const FormatException('Invalid native presentation time.');
    }
    return NativePresentationTime._(value, scale);
  }

  /// Round half away from zero (only nonnegative presentation times supported).
  /// BigInt avoids overflowing even for large native Int64 values.
  bool matchesRounded(Duration rounded) {
    final numerator = BigInt.from(value) * BigInt.from(1000000);
    final denominator = BigInt.from(timescale);
    final two = BigInt.from(2);
    final micros = (numerator * two + denominator) ~/ (denominator * two);
    return micros == BigInt.from(rounded.inMicroseconds);
  }

  /// Subtract in integer space before converting to seconds. Subtracting
  /// two absolute doubles can lose short intervals on a large timeline.
  double secondsSince(NativePresentationTime origin) {
    final (numerator, denominator) = _difference(origin);
    return numerator.toDouble() / denominator.toDouble();
  }

  /// Compare an exact elapsed interval with a rational duration.
  int compareGapSince(
    NativePresentationTime origin,
    NativePresentationTime interval,
  ) {
    final (numerator, denominator) = _difference(origin);
    return (numerator * BigInt.from(interval.timescale))
        .compareTo(denominator * BigInt.from(interval.value));
  }

  /// Exact positive elapsed-time bound, inclusive at the maximum.
  /// Never infer an interval from rounded microsecond navigation keys.
  bool isWithinGapSince(NativePresentationTime origin, Duration maximum) {
    final (numerator, denominator) = _difference(origin);
    return numerator > BigInt.zero &&
        numerator * BigInt.from(Duration.microsecondsPerSecond) <=
            denominator * BigInt.from(maximum.inMicroseconds);
  }

  /// Exact positive elapsed-time lower bound, inclusive at the minimum.
  bool isAtLeastGapSince(NativePresentationTime origin, Duration minimum) {
    final (numerator, denominator) = _difference(origin);
    return !minimum.isNegative &&
        numerator > BigInt.zero &&
        numerator * BigInt.from(Duration.microsecondsPerSecond) >=
            denominator * BigInt.from(minimum.inMicroseconds);
  }

  /// Later interval divided by earlier interval, only when both are positive
  /// and the exact ratio is within `1/maximumFactor` to `maximumFactor`.
  /// Convert to double only after checking the inclusive rational bounds.
  double? boundedAdjacentGapRatio(
    NativePresentationTime prior, NativePresentationTime middle, {
    required int maximumFactor,
  }) {
    if (maximumFactor < 1) return null;
    final (earlier, earlierScale) = middle._difference(prior);
    final (later, laterScale) = _difference(middle);
    if (earlier <= BigInt.zero || later <= BigInt.zero) return null;
    final numerator = later * earlierScale;
    final denominator = earlier * laterScale;
    final factor = BigInt.from(maximumFactor);
    if (numerator * factor < denominator || numerator > denominator * factor) {
      return null;
    }
    return numerator.toDouble() / denominator.toDouble();
  }

  (BigInt, BigInt) _difference(NativePresentationTime origin) {
    final numerator = BigInt.from(value) * BigInt.from(origin.timescale) -
        BigInt.from(origin.value) * BigInt.from(timescale);
    final denominator = BigInt.from(timescale) * BigInt.from(origin.timescale);
    return (numerator, denominator);
  }

  List<int> toPayload() => [value, timescale];

  int get _divisor => value.gcd(timescale);

  @override
  bool operator ==(Object other) =>
      other is NativePresentationTime &&
      value ~/ _divisor == other.value ~/ other._divisor &&
      timescale ~/ _divisor == other.timescale ~/ other._divisor;

  @override
  int get hashCode => Object.hash(value ~/ _divisor, timescale ~/ _divisor);
}
