import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/native_video_inspector.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';

const _channel = MethodChannel('test/native_video_inspector');
final _localUri = Uri.file('/tmp/clip.mp4');

LocalVideoStamp _stamp(int size) => LocalVideoStamp(
  resolvedPath: '/tmp/clip.mp4',
  size: size,
  modifiedUs: 1,
  changedUs: 1,
);

// Declarative test registration.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('local metadata carries the pre-inspection source stamp', () async {
    var reads = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'inspectVideo');
      expect(call.arguments, {'uri': _localUri.toString()});
      return {'uri': _localUri.toString()};
    });
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async {
        reads++;
        return _stamp(10);
      },
    );
    final result = await inspector.inspect(_localUri);
    expect(reads, 2);
    expect(result.metadata.localSource, _stamp(10));
  });

  test('source change during inspection rejects result', () async {
    var size = 10;
    messenger.setMockMethodCallHandler(_channel, (_) async {
      size++;
      return {'uri': _localUri.toString()};
    });
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => _stamp(size),
    );
    await expectLater(inspector.inspect(_localUri), throwsA(isA<LocalVideoSourceException>()));
  });

  test('content URI cannot acquire a local stamp', () async {
    final uri = Uri.parse('content://media/video/1');
    messenger.setMockMethodCallHandler(_channel, (_) async => {'uri': uri.toString()});
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => throw StateError('Unexpected file read'),
    );
    expect((await inspector.inspect(uri)).metadata.localSource, isNull);
  });

  test('native result must refer to the requested URI', () async {
    messenger.setMockMethodCallHandler(_channel, (_) async => {'uri': 'file:///tmp/other.mp4'});
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => _stamp(10),
    );
    await expectLater(inspector.inspect(_localUri), throwsFormatException);
  });
}
