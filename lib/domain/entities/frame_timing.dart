/// Identifies what the timestamp actually measures; arrival time is not
/// the time at which the sensor exposed the frame.
enum FrameTimestampSource {
  unknown,
  previewArrival,
  sensorCapture,
  videoPresentation,
}

class FrameTiming {
  const FrameTiming({
    required this.index,
    required this.timestamp,
    required this.source,
  });

  final int index;
  final Duration timestamp;
  final FrameTimestampSource source;

  bool get isSensorTimestamp => source == FrameTimestampSource.sensorCapture;

  bool isContinuousAfter(FrameTiming previous, Duration maximumGap) {
    final elapsed = timestamp - previous.timestamp;
    return index == previous.index + 1 &&
        source == previous.source &&
        !previous.timestamp.isNegative &&
        elapsed > Duration.zero &&
        elapsed <= maximumGap;
  }
}
