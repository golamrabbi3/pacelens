class SpeedUnits {
  const SpeedUnits._();

  static double metresPerSecondToKph(double metresPerSecond) =>
      metresPerSecond * 3.6;

  /// A finite rate for a nonnegative measured displacement and positive time.
  static double? distanceOverDurationKph(double metres, Duration elapsed) {
    if (!metres.isFinite || metres < 0 || elapsed <= Duration.zero) return null;
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final speed = metresPerSecondToKph(metres / seconds);
    return speed.isFinite ? speed : null;
  }

  static double metresPerSecondToMph(double metresPerSecond) =>
      metresPerSecond * 2.236936;
}
