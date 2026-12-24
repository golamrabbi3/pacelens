import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/native_video_timestamp_source.dart';

const _channel = MethodChannel('test/video_timestamp_index');
final _source = NativeVideoTimestampSource(methodChannel: _channel);
final _uri = Uri.file('/local/clip.mp4');
const _duration = Duration(milliseconds: 100);

void _mock(Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

// Declarative test registration.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => _mock(null));

  test('requests local timestamp candidates without nominal FPS', () async {
    _mock((call) async {
      expect(call.method, 'timestampIndex');
      expect(call.arguments, {'uri': _uri.toString()});
      return {'timestampsUs': [0, 8000, 24000]};
    });
    final index = await _source.load(videoUri: _uri, duration: _duration);
    expect(index.timestamps.last.inMicroseconds, 24000);
  });

  test('fails rather than using synthetic timestamps when unavailable', () async {
    await expectLater(
      _source.load(videoUri: _uri, duration: _duration),
      throwsA(isA<MissingPluginException>()),
    );
  });

  test('rejects missing payload and propagates busy error', () async {
    _mock((_) async => null);
    await expectLater(
      _source.load(videoUri: _uri, duration: _duration),
      throwsFormatException,
    );
    _mock((_) async => throw PlatformException(code: 'FRAME_BUSY'));
    await expectLater(
      _source.load(videoUri: _uri, duration: _duration),
      throwsA(isA<PlatformException>()),
    );
  });

  test('rejects network files before invoking channel', () async {
    _mock((_) async => fail('Channel must not be invoked.'));
    await expectLater(
      _source.load(videoUri: Uri.parse('https://example.com/a.mp4'), duration: _duration),
      throwsArgumentError,
    );
  });
}
