import 'native_presentation_time.dart';

typedef IosDeliveredSamples = ({
  int count,
  int validCount,
  int rejectedCount,
  int dropNotifications,
  int invalidIntervals,
  int adjacentIntervals,
  NativePresentationTime firstPts,
  NativePresentationTime lastPts,
  NativePresentationTime? minimumInterval,
  NativePresentationTime? maximumInterval,
  NativePresentationTime? continuousElapsed,
});

typedef IosWriterSamples = ({
  int acceptedCount,
  NativePresentationTime firstPts,
  NativePresentationTime lastPts,
});

typedef IosEncodedSamples = ({
  int sampleCount,
  int width,
  int height,
  int fileBytes,
  NativePresentationTime firstPts,
  NativePresentationTime lastPts,
  NativePresentationTime duration,
});

/// A reconciled compressed clip's reported evidence, not a sensor clock,
/// decoded-frame index or proof of physical capture accuracy.
class IosCaptureEvidence {
  const IosCaptureEvidence._(
    this.delivered, this.writer, this.encoded,
    this.nativeContractVersion, this.writerAcceptedPts,
  );

  final int nativeContractVersion;
  final List<NativePresentationTime>? writerAcceptedPts;

  final IosDeliveredSamples delivered;
  final IosWriterSamples writer;
  final IosEncodedSamples encoded;

  factory IosCaptureEvidence.fromMap(Map<Object?, Object?> map) {
    final version = map['version'];
    if (version is! int || (version != 1 && version != 2) ||
        map['source'] != 'avFoundationDeliveredSamplePts') {
      throw const FormatException('Unknown iOS capture evidence contract.');
    }
    final writer = _section(map, 'writer');
    final evidence = IosCaptureEvidence._(
      _delivered(_section(map, 'delivered')),
      _writer(writer),
      _encoded(_section(map, 'encoded')),
      version, _writerSequence(writer, version),
    );
    evidence._validate();
    return evidence;
  }

  void _validate() {
    if (!_validDelivery || !_validFile || !_validIntervals || !_validWriterSequence) {
      throw const FormatException('Contradictory iOS capture evidence.');
    }
  }

  static List<NativePresentationTime>? _writerSequence(
    Map<Object?, Object?> writer, int version,
  ) {
    if (version == 1 && !writer.containsKey('acceptedPts')) return null;
    final raw = writer['acceptedPts'];
    if (version != 2 || raw is! List<Object?> || raw.length < 2 ||
        raw.length > 2400 || raw.length != _count(writer, 'acceptedCount')) {
      throw const FormatException('Invalid iOS writer sequence.');
    }
    return List<NativePresentationTime>.unmodifiable(
      raw.map(NativePresentationTime.fromPayload),
    );
  }

  bool get _validWriterSequence {
    final sequence = writerAcceptedPts;
    if (sequence == null) return true;
    if (sequence.first != writer.firstPts || sequence.last != writer.lastPts) {
      return false;
    }
    for (var i = 1; i < sequence.length; i++) {
      if (_compare(sequence[i], sequence[i - 1]) <= 0) return false;
    }
    return _validWriterIntervals(sequence);
  }

  bool _validWriterIntervals(List<NativePresentationTime> sequence) {
    if (delivered.adjacentIntervals == 0) return true;
    var eligible = 0;
    var minSeen = false;
    var maxSeen = false;
    for (var i = 1; i < sequence.length; i++) {
      final lower = sequence[i].compareGapSince(sequence[i - 1], delivered.minimumInterval!);
      final upper = sequence[i].compareGapSince(sequence[i - 1], delivered.maximumInterval!);
      if (lower >= 0 && upper <= 0) eligible++;
      minSeen = minSeen || lower == 0;
      maxSeen = maxSeen || upper == 0;
    }
    return minSeen && maxSeen && eligible >= delivered.adjacentIntervals;
  }

  bool get _validDelivery =>
      writer.acceptedCount >= 2 && writer.acceptedCount <= 2400 &&
      delivered.count == writer.acceptedCount &&
      delivered.validCount == writer.acceptedCount &&
      delivered.rejectedCount == 0 && delivered.invalidIntervals == 0 &&
      delivered.adjacentIntervals < delivered.count &&
      delivered.count - 1 - delivered.adjacentIntervals <=
          delivered.dropNotifications &&
      delivered.firstPts == writer.firstPts &&
      delivered.lastPts == writer.lastPts;

  bool get _validFile =>
      encoded.sampleCount == writer.acceptedCount &&
      encoded.width >= 1 && encoded.width <= 4096 &&
      encoded.height >= 1 && encoded.height <= 4096 &&
      encoded.fileBytes >= 1 && encoded.fileBytes <= 128 * 1024 * 1024 &&
      encoded.firstPts.value == 0 && encoded.lastPts.value > 0 &&
      _matchesSpan(writer.firstPts, writer.lastPts, encoded.lastPts) &&
      _atMostSeconds(encoded.lastPts, 10) &&
      _atMostSeconds(encoded.duration, 11) &&
      _compare(encoded.duration, encoded.lastPts) > 0;

  bool get _validIntervals {
    final n = delivered.adjacentIntervals;
    final min = delivered.minimumInterval;
    final max = delivered.maximumInterval;
    if (n == 0) {
      return min == null && max == null && delivered.continuousElapsed == null;
    }
    if (min == null || max == null || min.value <= 0 || _compare(min, max) > 0) {
      return false;
    }
    return (n != 1 || min == max) &&
        _extremaFitSpan(min, max, n) && _validContinuity(n);
  }

  // A drop before the first or after the last delivery can leave all
  // adjacent intervals observed. Their extrema must still fit the span.
  bool _extremaFitSpan(NativePresentationTime min, NativePresentationTime max, int n) {
    final lower = _compareIntervalSum(min, max, n - 1);
    if (n < delivered.count - 1) return lower < 0;
    return lower <= 0 && _compareIntervalSum(max, min, n - 1) >= 0;
  }

  bool _validContinuity(int n) {
    if (delivered.dropNotifications != 0) {
      return delivered.continuousElapsed == null;
    }
    return n == delivered.count - 1 &&
        delivered.continuousElapsed == encoded.lastPts;
  }

  static IosDeliveredSamples _delivered(Map<Object?, Object?> map) => (
    count: _count(map, 'count'),
    validCount: _count(map, 'validCount'),
    rejectedCount: _count(map, 'rejectedCount'),
    dropNotifications: _count(map, 'dropNotifications'),
    invalidIntervals: _count(map, 'invalidIntervals'),
    adjacentIntervals: _count(map, 'adjacentIntervals'),
    firstPts: NativePresentationTime.fromPayload(map['firstPts']),
    lastPts: NativePresentationTime.fromPayload(map['lastPts']),
    minimumInterval: _optionalTime(map, 'minimumInterval'),
    maximumInterval: _optionalTime(map, 'maximumInterval'),
    continuousElapsed: _optionalTime(map, 'continuousElapsed'),
  );

  static IosWriterSamples _writer(Map<Object?, Object?> map) => (
    acceptedCount: _count(map, 'acceptedCount'),
    firstPts: NativePresentationTime.fromPayload(map['firstPts']),
    lastPts: NativePresentationTime.fromPayload(map['lastPts']),
  );

  static IosEncodedSamples _encoded(Map<Object?, Object?> map) => (
    sampleCount: _count(map, 'sampleCount'),
    width: _count(map, 'width'),
    height: _count(map, 'height'),
    fileBytes: _count(map, 'fileBytes'),
    firstPts: NativePresentationTime.fromPayload(map['firstPts']),
    lastPts: NativePresentationTime.fromPayload(map['lastPts']),
    duration: NativePresentationTime.fromPayload(map['duration']),
  );

  static Map<Object?, Object?> _section(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is! Map<Object?, Object?>) {
      throw const FormatException('Missing iOS capture evidence section.');
    }
    return value;
  }

  static int _count(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is! int || value < 0) {
      throw const FormatException('Invalid iOS capture evidence count.');
    }
    return value;
  }

  static NativePresentationTime? _optionalTime(
    Map<Object?, Object?> map,
    String key,
  ) => map.containsKey(key)
      ? NativePresentationTime.fromPayload(map[key])
      : null;

  static bool _matchesSpan(
    NativePresentationTime start,
    NativePresentationTime end,
    NativePresentationTime span,
  ) {
    final startScale = BigInt.from(start.timescale);
    final endScale = BigInt.from(end.timescale);
    final numerator = BigInt.from(end.value) * startScale -
        BigInt.from(start.value) * endScale;
    return numerator * BigInt.from(span.timescale) ==
        BigInt.from(span.value) * startScale * endScale;
  }

  /// A reported minimum and maximum must both actually fit in the span.
  int _compareIntervalSum(
    NativePresentationTime repeated,
    NativePresentationTime other,
    int count,
  ) {
    final a = BigInt.from(repeated.timescale);
    final b = BigInt.from(other.timescale);
    final numerator = BigInt.from(repeated.value) * b * BigInt.from(count) +
        BigInt.from(other.value) * a;
    final span = encoded.lastPts;
    return (numerator * BigInt.from(span.timescale))
        .compareTo(BigInt.from(span.value) * a * b);
  }

  static int _compare(NativePresentationTime a, NativePresentationTime b) =>
      (BigInt.from(a.value) * BigInt.from(b.timescale))
          .compareTo(BigInt.from(b.value) * BigInt.from(a.timescale));

  static bool _atMostSeconds(NativePresentationTime time, int seconds) =>
      BigInt.from(time.value) <= BigInt.from(time.timescale) * BigInt.from(seconds);
}
