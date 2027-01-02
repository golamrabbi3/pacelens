import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/native_recording_access.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/native_recording_status');
  const access = MethodChannelNativeRecordingAccess(channel: channel);
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final status in [
    NativeRecordingStatus.pending,
    NativeRecordingStatus.ready,
    NativeRecordingStatus.failed,
    NativeRecordingStatus.inactive,
  ]) {
    test('maps native ${status.name} snapshot', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getRecordingStatus');
        expect(call.arguments, isNull);
        return status.name;
      });
      expect(await access.readStatus(), status);
    });
  }

  for (final raw in [null, 'recording', 'unavailable']) {
    test('rejects unsupported status $raw', () async {
      messenger.setMockMethodCallHandler(channel, (_) async => raw);
      await expectLater(access.readStatus(), throwsFormatException);
    });
  }
}
