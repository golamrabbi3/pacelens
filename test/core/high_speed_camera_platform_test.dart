import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/high_speed_camera_platform.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';

import '../fixtures/android_encoded_sample_fixture.dart';
import '../fixtures/ios_capture_evidence_fixture.dart';

const _channel = MethodChannel('pacelens/high_speed_camera');

Map<String, Object?> _candidate({
  double minimum = 120,
  double maximum = 120,
  Object? width = 1920,
  String clock = 'androidRealtime',
}) => {
  'cameraId': 'rear',
  'width': width,
  'height': 1080,
  'minimumFps': minimum,
  'maximumFps': maximum,
  'isHighSpeed': true,
  'supportsStableTimestamps': true,
  'timestampClock': clock,
};

void _mock(Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

Map<String, Object?> _androidRecording() => iosRecordingFixture()
  ..remove('iosCaptureEvidence')
  ..['platform'] = 'android';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => _mock(null));

  test('rejects malformed candidates, retains both advertised ranges and no stability claim', () async {
    final fixed = _candidate();
    final variable = _candidate(minimum: 30);
    _mock((call) async {
      expect(call.method, 'getSupportedProfiles');
      return [fixed, fixed, variable, _candidate(width: -1),
        _candidate(width: '1920'), _candidate(width: double.infinity),
        _candidate(minimum: 121), _candidate(maximum: double.nan),
        _candidate(maximum: 59.94, minimum: 30), {'cameraId': 'rear'}];
    });
    final profiles = await MethodChannelHighSpeedCameraPlatform().getSupportedProfiles();
    expect(profiles.map((p) => p.minimumFps), [120, 30]);
    expect(profiles.every((p) => p.isCaptureCandidate), isTrue);
    expect(profiles.every((p) => !p.supportsStableTimestamps && !p.isUsable), isTrue);
    expect(profiles.first.timestampClock, CameraTimestampClock.androidRealtime);
    expect(profiles.first.hasFixedRate, isTrue);
    expect(profiles.last.hasFixedRate, isFalse);
  });

  test('missing and unrecognized clock metadata remain unknown', () {
    final map = _candidate(clock: 'futureClock')..remove('supportsStableTimestamps');
    final profile = CameraCaptureProfile.fromMap(map);
    expect(profile.timestampClock, CameraTimestampClock.unknown);
    expect(profile.supportsStableTimestamps, isFalse);
    expect(profile.toMap()['timestampClock'], 'unknown');
    expect(profile.isCaptureCandidate, isTrue);
  });

  test('preserves distinct native format tokens without a stability claim', () async {
    final first = _candidate(clock: 'unknown')..['nativeFormatId'] = 'ios-v1:first';
    final second = _candidate(clock: 'unknown')..['nativeFormatId'] = 'ios-v1:second';
    _mock((_) async => [first, first, second]);
    final profiles = await MethodChannelHighSpeedCameraPlatform().getSupportedProfiles();
    expect(profiles.map((p) => p.nativeFormatId).toSet(), {'ios-v1:first', 'ios-v1:second'});
    expect(profiles.length, 2);
    expect(profiles.every((p) => !p.supportsStableTimestamps), isTrue);
    expect(profiles.map((p) => p.toMap()['nativeFormatId']).toSet(), {'ios-v1:first', 'ios-v1:second'});
  });

  test('initialize propagates unsupported native capture instead of success', () async {
    _mock((call) async {
      expect(call.method, 'initialize');
      throw PlatformException(code: 'UNSUPPORTED_NATIVE_CAPTURE');
    });
    final profile = CameraCaptureProfile.fromMap(_candidate());
    await expectLater(MethodChannelHighSpeedCameraPlatform().initialize(profile),
      throwsA(isA<PlatformException>().having(
        (error) => error.code, 'code', 'UNSUPPORTED_NATIVE_CAPTURE')));
  });

  test('retains iOS evidence separately from Android cadence', () async {
    _mock((_) async => iosRecordingFixture());
    final video = await MethodChannelHighSpeedCameraPlatform().stopRecording();
    expect(video.iosCaptureEvidence!.encoded.sampleCount, 3);
    expect(video.captureCadence, isNull);
    expect(video.nominalFps, isNull);
    expect(video.motionScore, isNull);
  });

  test('recordings without the new evidence key remain compatible', () async {
    _mock((_) async => iosRecordingFixture()..remove('iosCaptureEvidence'));
    final video = await MethodChannelHighSpeedCameraPlatform().stopRecording();
    expect(video.iosCaptureEvidence, isNull);
  });

  test('retains optional Android compressed inspection', () async {
    _mock((_) async => _androidRecording());
    final platform = MethodChannelHighSpeedCameraPlatform();
    expect((await platform.stopRecording()).encodedSampleInspection, isNull);
    _mock((_) async => _androidRecording()
      ..['encodedSampleInspection'] = androidEncodedSampleMap);
    final clip = await platform.stopRecording();
    expect(clip.encodedSampleInspection!.sampleCount, 3);
    expect(clip.captureCadence, isNull);
  });

  test('rejects mixed-platform or malformed compressed inspection', () async {
    for (final map in [
      iosRecordingFixture()..['encodedSampleInspection'] = androidEncodedSampleMap,
      _androidRecording()..['encodedSampleInspection'] = null,
      _androidRecording()..['encodedSampleInspection'] = {'source': 'sensor'},
    ]) {
      _mock((_) async => map);
      await expectLater(MethodChannelHighSpeedCameraPlatform().stopRecording(),
        throwsFormatException);
    }
  });

  test('rejects mismatched iOS recording evidence envelopes', () async {
    for (final (key, value) in <(String, Object?)>[
      ('platform', 'android'), ('width', 17), ('durationUs', 33334),
      ('iosCaptureEvidence', null), ('durationUs', null),
    ]) {
      _mock((_) async => iosRecordingFixture()..[key] = value);
      await expectLater(
        MethodChannelHighSpeedCameraPlatform().stopRecording(),
        throwsFormatException,
      );
    }
  });
}
