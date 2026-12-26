import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/features/recording/native_capture_gate.dart';

CameraCaptureProfile _profile({
  String? format,
  double minimum = 120,
  double maximum = 120,
  int width = 1280,
}) => CameraCaptureProfile(
  cameraId: 'rear',
  width: width,
  height: 720,
  minimumFps: minimum,
  maximumFps: maximum,
  isHighSpeed: true,
  supportsStableTimestamps: false,
  nativeFormatId: format,
);

void main() {
  test('iOS requires exact native format and fixed bounded rate', () {
    bool allowed(CameraCaptureProfile candidate) => canOpenNativeCapture(
      candidate, platform: TargetPlatform.iOS, debugBuild: true, web: false,
    );
    expect(allowed(_profile(format: 'ios-v1:format')), isTrue);
    expect(allowed(_profile()), isFalse);
    expect(allowed(_profile(format: 'ios-v1:')), isFalse);
    expect(allowed(_profile(format: 'android')), isFalse);
    expect(allowed(_profile(format: 'ios-v1:format', minimum: 60)), isFalse);
    expect(allowed(_profile(format: 'ios-v1:format', maximum: 480, minimum: 480)), isFalse);
    expect(allowed(_profile(format: 'ios-v1:format', width: 4097)), isFalse);
  });

  test('Android retains fixed candidate entry and other builds stay blocked', () {
    final candidate = _profile(format: 'ios-v1:format');
    expect(canOpenNativeCapture(_profile(), platform: TargetPlatform.android,
      debugBuild: true, web: false), isTrue);
    expect(canOpenNativeCapture(candidate, platform: TargetPlatform.iOS,
      debugBuild: false, web: false), isFalse);
    expect(canOpenNativeCapture(candidate, platform: TargetPlatform.iOS,
      debugBuild: true, web: true), isFalse);
    expect(canOpenNativeCapture(candidate, platform: TargetPlatform.macOS,
      debugBuild: true, web: false), isFalse);
    expect(canOpenNativeCapture(null, platform: TargetPlatform.iOS,
      debugBuild: true, web: false), isFalse);
  });
}
