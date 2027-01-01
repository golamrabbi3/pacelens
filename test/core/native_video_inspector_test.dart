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

Map<String, Object?> _payload(Uri uri) => {
  'uri': uri.toString(),
  'width': 1280,
  'height': 720,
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
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('local metadata carries the pre-inspection source stamp', () async {
    var reads = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'inspectVideo');
      expect(call.arguments, {'uri': _localUri.toString()});
      return _payload(_localUri);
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
      return _payload(_localUri);
    });
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => _stamp(size),
    );
    await expectLater(inspector.inspect(_localUri), throwsA(isA<LocalVideoSourceException>()));
  });

  test('content URI cannot acquire a local stamp', () async {
    final uri = Uri.parse('content://media/video/1');
    messenger.setMockMethodCallHandler(_channel, (_) async => _payload(uri));
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => throw StateError('Unexpected file read'),
    );
    expect((await inspector.inspect(uri)).metadata.localSource, isNull);
  });

  test('incomplete native metadata is a format error', () async {
    messenger.setMockMethodCallHandler(
      _channel, (_) async => {'uri': _localUri.toString()},
    );
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => _stamp(10),
    );
    await expectLater(inspector.inspect(_localUri), throwsFormatException);
  });

  test('native result must refer to the requested URI', () async {
    messenger.setMockMethodCallHandler(_channel, (_) async => _payload(Uri.file('/tmp/other.mp4')));
    final inspector = MethodChannelNativeVideoInspector(
      methodChannel: _channel,
      stampReader: (_) async => _stamp(10),
    );
    await expectLater(inspector.inspect(_localUri), throwsFormatException);
  });
}
