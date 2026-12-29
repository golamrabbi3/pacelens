import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/high_speed_camera_platform.dart';
import 'package:pacelens/domain/entities/native_capture_cadence.dart';

import '../fixtures/native_capture_cadence_fixture.dart';

const _channel = MethodChannel('pacelens/high_speed_camera');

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
    final cadence = NativeCaptureCadence.fromMap(androidCaptureCadenceFixture);
    expect(cadence.continuousElapsedNs, 8333333);
    expect(cadence.minimumIntervalNs, 4166666);
    expect(cadence.maximumIntervalNs, 4166667);
    expect(cadence.observedResultFps, closeTo(240, 0.001));
    expect(cadence.missingOrInvalidTimestampCount, 0);
  });

  test('loss, missing timestamps or discontinuity cannot assert a continuous rate', () {
    final cadence = NativeCaptureCadence.fromMap({...androidCaptureCadenceFixture,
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
      expect(() => NativeCaptureCadence.fromMap({...androidCaptureCadenceFixture, ...edit}), throwsFormatException);
    }
  });

  test('rejects spans that enclose the average but cannot contain both extrema', () {
    for (final elapsed in [8333332, 8333334]) {
      expect(() => NativeCaptureCadence.fromMap({
        ...androidCaptureCadenceFixture, 'continuousElapsedNs': elapsed,
      }), throwsFormatException);
    }
  });

  test('longer sequences allow intermediate intervals within exact extrema', () {
    final report = {...androidCaptureCadenceFixture,
      'resultCount': 4, 'validTimestampCount': 4, 'adjacentIntervals': 3,
      'minimumIntervalNs': 4, 'maximumIntervalNs': 8,
    };
    for (final elapsed in [16, 18, 20]) {
      expect(NativeCaptureCadence.fromMap({...report, 'continuousElapsedNs': elapsed})
          .continuousElapsedNs, elapsed);
    }
    for (final elapsed in [15, 21]) {
      expect(() => NativeCaptureCadence.fromMap({...report, 'continuousElapsedNs': elapsed}),
        throwsFormatException);
    }
  });

  test('interval sum uses integer space without overflowing native Int64', () {
    final report = {...androidCaptureCadenceFixture,
      'minimumIntervalNs': 4611686018427387903,
      'maximumIntervalNs': 4611686018427387904,
      'continuousElapsedNs': 9223372036854775807,
    };
    expect(NativeCaptureCadence.fromMap(report).continuousElapsedNs, 9223372036854775807);
    expect(() => NativeCaptureCadence.fromMap({...report, 'minimumIntervalNs': 1,
      'continuousElapsedNs': 3}), throwsFormatException);
  });

  test('retains immutable complete relative result offsets', () {
    final cadence = NativeCaptureCadence.fromMap({
      ...androidCaptureCadenceFixture,
      'continuousResultOffsetsNs': [0, 4166667, 8333333],
    });
    expect(cadence.continuousResultOffsetsNs, [0, 4166667, 8333333]);
    expect(() => cadence.continuousResultOffsetsNs!.clear(), throwsUnsupportedError);
    expect(NativeCaptureCadence.fromMap(androidCaptureCadenceFixture)
        .continuousResultOffsetsNs, isNull);
  });

  test('rejects faulted, incomplete, nonincreasing or inconsistent offsets', () {
    for (final offsets in [
      [1, 4166667, 8333333], [0, 8333333], [0, 0, 8333333],
      [0, 4166665, 8333333], [0, 4166667, 8333334],
      [0, 4166667.0, 8333333], List.filled(2401, 0),
    ]) {
      expect(() => NativeCaptureCadence.fromMap({
        ...androidCaptureCadenceFixture, 'continuousResultOffsetsNs': offsets,
      }), throwsFormatException);
    }
    expect(() => NativeCaptureCadence.fromMap({
      ...androidCaptureCadenceFixture, 'lostBuffers': 1,
      'continuousElapsedNs': null, 'continuousResultOffsetsNs': [0, 4166667, 8333333],
    }), throwsFormatException);
  });

  test('exact container duration and absent nominal rate/motion stay distinct', () async {
    final payload = _recorded(androidCaptureCadenceFixture)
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
    payload = _recorded(androidCaptureCadenceFixture);
    expect((await platform.stopRecording()).captureCadence?.continuousElapsedNs, 8333333);
    payload = _recorded({'source': 'previewArrival'});
    await expectLater(platform.stopRecording(), throwsFormatException);
  });
}
