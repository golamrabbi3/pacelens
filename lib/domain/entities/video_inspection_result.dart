import 'local_video_stamp.dart';
import 'video_frame.dart';

class VideoInspectionResult {
  const VideoInspectionResult({
    required this.metadata,
    required this.sampledFrameCount,
    required this.hasMonotonicTimestamps,
    required this.hasDuplicatedTimestamps,
    required this.hasIrregularFrameSpacing,
    required this.averageFrameInterval,
    required this.warnings,
  });

  static const _maxSampleCount = 1800;

  final VideoMetadata metadata;
  final int sampledFrameCount;
  final bool hasMonotonicTimestamps;
  final bool hasDuplicatedTimestamps;
  final bool hasIrregularFrameSpacing;
  final Duration? averageFrameInterval;
  final List<String> warnings;

  bool get isSupported {
    return metadata.nominalFps.isFinite &&
        metadata.nominalFps >= 60 &&
        metadata.width > 0 &&
        metadata.height > 0 &&
        metadata.duration.inMicroseconds > 0 &&
        sampledFrameCount >= 4 &&
        sampledFrameCount <= _maxSampleCount &&
        (averageFrameInterval?.inMicroseconds ?? 0) > 0 &&
        metadata.hasStableTimestamps &&
        hasMonotonicTimestamps &&
        !hasDuplicatedTimestamps;
  }

  factory VideoInspectionResult.fromMap(
    Map<Object?, Object?> map, {
    LocalVideoStamp? localSource,
  }) {
    return VideoInspectionResult(
      metadata: _metadata(map, localSource),
      sampledFrameCount: _sampleCount(map),
      hasMonotonicTimestamps: _required<bool>(map, 'hasMonotonicTimestamps'),
      hasDuplicatedTimestamps: _required<bool>(map, 'hasDuplicatedTimestamps'),
      hasIrregularFrameSpacing: _required<bool>(map, 'hasIrregularFrameSpacing'),
      averageFrameInterval: _averageInterval(map),
      warnings: _warnings(map),
    );
  }

  static VideoMetadata _metadata(
    Map<Object?, Object?> map,
    LocalVideoStamp? localSource,
  ) => VideoMetadata(
    uri: Uri.parse(_required<String>(map, 'uri')),
    localSource: localSource,
    width: _nonnegative(map, 'width'),
    height: _nonnegative(map, 'height'),
    nominalFps: _nominalFps(map),
    duration: Duration(microseconds: _nonnegative(map, 'durationUs')),
    hasStableTimestamps: _required<bool>(map, 'hasStableTimestamps'),
    isLikelyReencoded: _required<bool>(map, 'isLikelyReencoded'),
  );

  static T _required<T>(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is! T) throw FormatException('Invalid video inspection: $key.');
    return value;
  }

  static int _nonnegative(Map<Object?, Object?> map, String key) {
    final value = _required<int>(map, key);
    if (value < 0) throw FormatException('Invalid video inspection: $key.');
    return value;
  }

  static int _sampleCount(Map<Object?, Object?> map) {
    final count = _nonnegative(map, 'sampledFrameCount');
    if (count > _maxSampleCount) {
      throw const FormatException('Video inspection sample limit exceeded.');
    }
    return count;
  }

  static double _nominalFps(Map<Object?, Object?> map) {
    final fps = _required<num>(map, 'nominalFps').toDouble();
    if (!fps.isFinite || fps < 0) {
      throw const FormatException('Invalid video inspection FPS.');
    }
    return fps;
  }

  static Duration? _averageInterval(Map<Object?, Object?> map) {
    const key = 'averageFrameIntervalUs';
    if (map.containsKey(key) && map[key] == null) return null;
    final interval = _nonnegative(map, key);
    if (interval == 0) {
      throw const FormatException('Invalid video inspection interval.');
    }
    return Duration(microseconds: interval);
  }

  static List<String> _warnings(Map<Object?, Object?> map) {
    final warnings = _required<List<Object?>>(map, 'warnings');
    if (warnings.any((warning) => warning is! String)) {
      throw const FormatException('Invalid video inspection warnings.');
    }
    return List<String>.unmodifiable(warnings.cast<String>());
  }
}
