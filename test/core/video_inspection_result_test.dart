import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/video_inspection_result.dart';

Map<String, Object?> _validPayload() => {
  'uri': 'file:///tmp/clip.mov',
  'width': 1920,
  'height': 1080,
  'nominalFps': 120.0,
  'durationUs': 1000000,
  'hasStableTimestamps': true,
  'isLikelyReencoded': false,
  'sampledFrameCount': 120,
  'hasMonotonicTimestamps': true,
  'hasDuplicatedTimestamps': false,
  'hasIrregularFrameSpacing': false,
  'averageFrameIntervalUs': 8333,
  'warnings': <String>[],
};

// Declarative test registration.
void main() {
  test(
    'parses native video inspection payload and supports valid timestamps',
    () {
      final result = VideoInspectionResult.fromMap({
        'uri': 'file:///tmp/delivery.mov',
        'width': 1920,
        'height': 1080,
        'nominalFps': 120.0,
        'durationUs': 2 * 1000 * 1000,
        'hasStableTimestamps': true,
        'isLikelyReencoded': false,
        'sampledFrameCount': 240,
        'hasMonotonicTimestamps': true,
        'hasDuplicatedTimestamps': false,
        'hasIrregularFrameSpacing': false,
        'averageFrameIntervalUs': 8333,
        'warnings': <Object?>[],
      });

      expect(result.isSupported, isTrue);
      expect(result.metadata.width, 1920);
      expect(result.metadata.nominalFps, 120);
      expect(result.averageFrameInterval!.inMicroseconds, 8333);
    },
  );

  test('rejects video below 60 fps or duplicated timestamps', () {
    final lowFps = VideoInspectionResult.fromMap({
      'uri': 'file:///tmp/slow.mov',
      'width': 1280,
      'height': 720,
      'nominalFps': 30.0,
      'durationUs': 1 * 1000 * 1000,
      'hasStableTimestamps': true,
      'isLikelyReencoded': false,
      'sampledFrameCount': 30,
      'hasMonotonicTimestamps': true,
      'hasDuplicatedTimestamps': false,
      'hasIrregularFrameSpacing': false,
      'averageFrameIntervalUs': 33333,
      'warnings': <Object?>['Video below 60 FPS is not suitable for analysis.'],
    });
    final duplicated = VideoInspectionResult.fromMap({
      'uri': 'file:///tmp/duplicate.mov',
      'width': 1920,
      'height': 1080,
      'nominalFps': 120.0,
      'durationUs': 1 * 1000 * 1000,
      'hasStableTimestamps': false,
      'isLikelyReencoded': false,
      'sampledFrameCount': 120,
      'hasMonotonicTimestamps': false,
      'hasDuplicatedTimestamps': true,
      'hasIrregularFrameSpacing': false,
      'averageFrameIntervalUs': 8333,
      'warnings': <Object?>['Video timestamps are not reliable enough.'],
    });

    expect(lowFps.isSupported, isFalse);
    expect(duplicated.isSupported, isFalse);
  });

  test('missing native observations are never defaulted', () {
    for (final key in _validPayload().keys) {
      final map = _validPayload()..remove(key);
      expect(() => VideoInspectionResult.fromMap(map),
          throwsFormatException, reason: key);
    }
  });

  test('rejects malformed native sample fields without coercion', () {
    final invalid = <String, Object>{
      'width': 1920.5, 'height': -1, 'durationUs': 1.5,
      'nominalFps': double.infinity, 'sampledFrameCount': 1801,
      'hasStableTimestamps': 1, 'isLikelyReencoded': 'false',
      'averageFrameIntervalUs': 0, 'warnings': [42],
    };
    for (final entry in invalid.entries) {
      final map = _validPayload()..[entry.key] = entry.value;
      expect(() => VideoInspectionResult.fromMap(map),
          throwsFormatException, reason: entry.key);
    }
  });

  test('unknown or insufficient prefix evidence is not supported', () {
    final unsupported = <String, Object?>{
      'width': 0, 'height': 0, 'durationUs': 0,
      'nominalFps': 0.0, 'sampledFrameCount': 3,
      'averageFrameIntervalUs': null,
    };
    for (final entry in unsupported.entries) {
      final map = _validPayload()..[entry.key] = entry.value;
      expect(VideoInspectionResult.fromMap(map).isSupported, isFalse,
          reason: entry.key);
    }
  });

  test('irregular but increasing PTS remains usable for timestamp analysis', () {
    final map = _validPayload()..['hasIrregularFrameSpacing'] = true;
    expect(VideoInspectionResult.fromMap(map).isSupported, isTrue);
  });
}
