import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/native_selected_video_frame_source.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';

const _channel = MethodChannel('test/video_preview');
final _source = NativeSelectedVideoFrameSource(methodChannel: _channel);
final _localUri = Uri.file('/local/clip.mov');

void _mock(Future<Object?> Function(MethodCall) handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

Map<String, Object?> _preview() => {
  'actualTimestampUs': 123456,
  'width': 1,
  'height': 1,
  'pngBytes': base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4'
    'z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
  ),
};

Future<SelectedVideoFrame> _request() => _source.frameAt(
  videoUri: _localUri,
  timestamp: const Duration(milliseconds: 125),
);

void _checkRequest(MethodCall call) {
  expect(call.method, 'frameAt');
  expect(call.arguments, {
    'uri': _localUri.toString(),
    'timestampUs': 125000,
  });
}

// Declarative test registration; individual test bodies remain small.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('unsupported native channel is reported as unavailable', () async {
    expect(await _source.isSupported(), isFalse);
  });

  test('existing native capability is reported', () async {
    _mock((call) async {
      expect(call.method, 'isSupported');
      return true;
    });
    expect(await _source.isSupported(), isTrue);
  });

  test('uses decoder timestamp rather than requested timestamp', () async {
    _mock((call) async {
      _checkRequest(call);
      return _preview();
    });
    final frame = await _request();
    expect(frame.timestamp, const Duration(microseconds: 123456));
    expect(frame.width, 1);
    expect(frame.height, 1);
    expect(frame.pngBytes, _preview()['pngBytes']);
  });

  test('sends original native time and validates actual response', () async {
    const target = Duration(microseconds: 33333);
    final native = NativePresentationTime.parse([1, 30], target)!;
    _mock((call) async {
      expect(call.arguments, {
        'uri': _localUri.toString(), 'timestampUs': 33333, 'nativeTime': [1, 30],
      });
      return _preview()
        ..['actualTimestampUs'] = 33333
        ..['nativeTime'] = [2, 60];
    });
    final frame = await _source.frameAt(videoUri: _localUri, timestamp: target, nativeTime: native);
    expect(frame.nativeTime, native);
  });

  test('rejects nonlocal URI before invoking decoder', () async {
    _mock((_) async => fail('Native channel must not be invoked.'));
    await expectLater(
      _source.frameAt(
        videoUri: Uri.parse('https://example.com/clip.mov'),
        timestamp: Duration.zero,
      ),
      throwsArgumentError,
    );
  });

  test('rejects negative requested timestamp', () async {
    await expectLater(
      _source.frameAt(
        videoUri: _localUri,
        timestamp: const Duration(microseconds: -1),
      ),
      throwsArgumentError,
    );
  });

  test('rejects absent response', () async {
    _mock((_) async => null);
    await expectLater(_request(), throwsFormatException);
  });

  test('propagates decoder errors without synthesizing an image', () async {
    _mock((_) async => throw PlatformException(code: 'FRAME_BUSY'));
    await expectLater(_request(), throwsA(isA<PlatformException>()));
  });

  test('rejects unknown, negative or fractional timestamps', () {
    for (final timestamp in [null, -1, 1.5]) {
      final map = _preview()..['actualTimestampUs'] = timestamp;
      expect(() => SelectedVideoFrame.fromMap(map), throwsFormatException);
    }
  });

  test('rejects oversized dimensions and encoded buffers', () {
    final largeImage = _preview()..['width'] = 641;
    final largeBuffer = _preview()
      ..['pngBytes'] = Uint8List(SelectedVideoFrame.maxEncodedBytes + 1);
    expect(() => SelectedVideoFrame.fromMap(largeImage), throwsFormatException);
    expect(() => SelectedVideoFrame.fromMap(largeBuffer), throwsFormatException);
  });

  test('rejects PNG header mismatch and non-image data', () {
    final mismatch = _preview()..['height'] = 2;
    final malformed = _preview()..['pngBytes'] = Uint8List(33);
    expect(() => SelectedVideoFrame.fromMap(mismatch), throwsFormatException);
    expect(() => SelectedVideoFrame.fromMap(malformed), throwsFormatException);
  });
}
