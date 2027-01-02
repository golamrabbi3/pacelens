/// Summary of compressed video sample PTS in MediaExtractor order.
/// This is neither decoded-frame evidence nor a sensor cadence measurement.
class AndroidEncodedSampleInspection {
  const AndroidEncodedSampleInspection._({
    required this.sampleCount,
    required this.minimumPtsUs,
    required this.maximumPtsUs,
    required this.nonIncreasingTransitions,
  });

  static const source = 'mediaExtractorCompressedSamplePtsUs';
  static const maximumSamples = 12000;

  final int sampleCount;
  final int minimumPtsUs;
  final int maximumPtsUs;
  final int nonIncreasingTransitions;

  factory AndroidEncodedSampleInspection.fromMap(
    Map<Object?, Object?> map, {
    required Duration duration,
  }) {
    if (map['source'] != source) throw const FormatException('Unknown sample source.');
    final evidence = AndroidEncodedSampleInspection._(
      sampleCount: _integer(map['sampleCount']),
      minimumPtsUs: _integer(map['minimumPtsUs']),
      maximumPtsUs: _integer(map['maximumPtsUs']),
      nonIncreasingTransitions: _integer(map['nonIncreasingTransitions']),
    );
    if (!evidence.matchesDuration(duration)) {
      throw const FormatException('Invalid compressed sample inspection.');
    }
    return evidence;
  }

  bool matchesDuration(Duration duration) =>
      sampleCount >= 2 &&
      sampleCount <= maximumSamples &&
      minimumPtsUs >= 0 &&
      maximumPtsUs >= minimumPtsUs &&
      maximumPtsUs < duration.inMicroseconds &&
      nonIncreasingTransitions >= 0 &&
      nonIncreasingTransitions < sampleCount &&
      _consistentTransitions;

  bool get _consistentTransitions {
    final span = maximumPtsUs - minimumPtsUs;
    if (span == 0) return nonIncreasingTransitions == sampleCount - 1;
    return nonIncreasingTransitions != 0 || span >= sampleCount - 1;
  }

  static int _integer(Object? value) {
    if (value is int) return value;
    throw const FormatException('Expected integer compressed sample evidence.');
  }
}
