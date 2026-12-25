import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/high_speed_camera_platform.dart';
import 'package:pacelens/domain/entities/native_capture_cadence.dart';

const _channel = MethodChannel('pacelens/high_speed_camera');
const _clean = <Object?, Object?>{
  'source': 'camera2CaptureResult',
  'resultCount': 3,
  'validTimestampCount': 3,
  'frameDiscontinuities': 0,
  'nonIncreasingTimestamps': 0,
  'failedCaptures': 0,
  'lostBuffers': 0,
  'abortedSequences': 0,
  'adjacentIntervals': 2,
  'minimumIntervalNs': 4166666,
  'maximumIntervalNs': 4166667,
  'continuousElapsedNs': 8333333,
};

Map<Object?, Object?> _recorded(Object? cadence) => {
  'uri': 'file:///fixture/capture.mp4',
  'width': 1280, 'height': 720, 'nominalFps': 240.0,
  'durationMs': 10, 'platform': 'android',
  'cameraProfile': {
    'cameraId': 'rear', 'width': 1280, 'height': 720,
    'minimumFps': 240.0, 'maximumFps': 240.0,
    'isHighSpeed': true, 'supportsStableTimestamps': false,
  },
  'captureCadence': cadence,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, null));

  test('retains exact nanoseconds and computes only observed result cadence', () {
    final cadence = NativeCaptureCadence.fromMap(_clean);
    expect(cadence.continuousElapsedNs, 8333333);
    expect(cadence.minimumIntervalNs, 4166666);
    expect(cadence.maximumIntervalNs, 4166667);
    expect(cadence.observedResultFps, closeTo(240, 0.001));
    expect(cadence.missingOrInvalidTimestampCount, 0);
  });

  test('loss, missing timestamps or discontinuity cannot assert a continuous rate', () {
    final cadence = NativeCaptureCadence.fromMap({..._clean,
      'resultCount': 5, 'validTimestampCount': 4, 'frameDiscontinuities': 1,
      'adjacentIntervals': 1, 'lostBuffers': 1,
      'maximumIntervalNs': 4166666,
      'continuousElapsedNs': null,
    });
    expect(cadence.missingOrInvalidTimestampCount, 1);
    expect(cadence.lostBuffers, 1);
    expect(cadence.observedResultFps, isNull);
  });

  test('rejects inconsistent, malformed or mislabeled native summaries', () {
    for (final edit in <Map<Object?, Object?>>[
      {'source': 'previewArrival'}, {'resultCount': -1},
      {'validTimestampCount': 4}, {'adjacentIntervals': 3},
      {'minimumIntervalNs': 4166668}, {'continuousElapsedNs': 9000000},
      {'continuousElapsedNs': null}, {'lostBuffers': 1},
      {'nonIncreasingTimestamps': 1}, {'maximumIntervalNs': 4166667.5},
    ]) {
      expect(() => NativeCaptureCadence.fromMap({..._clean, ...edit}), throwsFormatException);
    }
  });

  test('exact container duration and absent nominal rate/motion stay distinct', () async {
    final payload = _recorded(_clean)
      ..['durationUs'] = 8333
      ..['nominalFps'] = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async => payload);
    final platform = MethodChannelHighSpeedCameraPlatform();
    final recording = await platform.stopRecording();
    expect(recording.duration.inMicroseconds, 8333);
    expect(recording.nominalFps, isNull);
    expect(recording.motionScore, isNull);
    payload['durationUs'] = 0;
    await expectLater(platform.stopRecording(), throwsFormatException);
  });

  test('missing capture evidence stays absent; valid evidence is parsed from stop', () async {
    var payload = _recorded(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'stopRecording');
      return payload;
    });
    final platform = MethodChannelHighSpeedCameraPlatform();
    expect((await platform.stopRecording()).captureCadence, isNull);
    payload = _recorded(_clean);
    expect((await platform.stopRecording()).captureCadence?.continuousElapsedNs, 8333333);
    payload = _recorded({'source': 'previewArrival'});
    await expectLater(platform.stopRecording(), throwsFormatException);
  });
}
