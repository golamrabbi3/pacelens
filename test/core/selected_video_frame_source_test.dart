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

Uint8List _png() => _preview()['pngBytes'] as Uint8List;

void _rejectPng(Uint8List bytes) {
  final map = _preview()..['pngBytes'] = bytes;
  expect(() => SelectedVideoFrame.fromMap(map), throwsFormatException);
}

Uint8List _insertChunk(Uint8List chunk) {
  final png = _png();
  return Uint8List.fromList([...png.take(33), ...chunk, ...png.skip(33)]);
}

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

  test('native-time request rejects missing or unequal returned rational PTS', () async {
    const target = Duration(microseconds: 33333);
    final native = NativePresentationTime.parse([1, 30], target)!;
    for (final returned in <List<int>?>[null, [33333, 1000000]]) {
      _mock((_) async => _preview()
        ..['actualTimestampUs'] = 33333
        ..['nativeTime'] = returned);
      await expectLater(
        _source.frameAt(videoUri: _localUri, timestamp: target, nativeTime: native),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'FRAME_NOT_EXACT')),
      );
    }
  });

  test('native-time request rejects a later decoded timestamp', () async {
    const target = Duration(microseconds: 33333);
    final native = NativePresentationTime.parse([1, 30], target)!;
    _mock((_) async => _preview()
      ..['actualTimestampUs'] = 66667
      ..['nativeTime'] = [2, 30]);
    await expectLater(
      _source.frameAt(videoUri: _localUri, timestamp: target, nativeTime: native),
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'FRAME_NOT_EXACT')),
    );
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

  test('rejects header-only, truncated and missing-end PNG containers', () {
    final png = _png();
    for (final length in [33, png.length - 12, png.length - 1]) {
      _rejectPng(Uint8List.sublistView(png, 0, length));
    }
  });

  test('rejects out-of-buffer lengths and bytes after the end chunk', () {
    final png = _png();
    final oversized = Uint8List.fromList(png);
    ByteData.sublistView(oversized).setUint32(33, 0xffffffff);
    _rejectPng(oversized);
    _rejectPng(Uint8List.fromList([...png, 0]));
  });

  test('rejects missing image data and repeated image headers', () {
    final png = _png();
    _rejectPng(Uint8List.fromList([...png.take(33), ...png.skip(png.length - 12)]));
    _rejectPng(_insertChunk(Uint8List.sublistView(png, 8, 33)));
  });

  test('rejects animation chunks rather than identifying a multi-image preview', () {
    for (final encoded in [
      'AAAACGFjVEwAAAACAAAAAPONk3A=',
      'AAAAGmZjVEwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASRxwY=',
      'AAAACGZkQVQAAAAAAAAAAAJxltk=',
    ]) {
      _rejectPng(_insertChunk(base64Decode(encoded)));
    }
  });

  test('native response with a valid header but incomplete image fails closed', () async {
    _mock((_) async => _preview()..['pngBytes'] = Uint8List.sublistView(_png(), 0, 33));
    await expectLater(_request(), throwsFormatException);
  });

  test('rejects nonconsecutive image data even with a valid ancillary chunk', () {
    _rejectPng(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAABUlEQVR4nGP4z++X'
      'bTYAAAAJdEVYdGtleQB2YWx1ZQS+AoQAAAAHSURBVMAAAAMBAQCPJ7A3AAAAAElFTkSuQmCC',
    ));
  });

  test('accepts ancillary chunks before or after consecutive image data', () {
    for (final encoded in [
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAACXRFWHRrZXkAdmFsdWUE'
      'vgKEAAAABUlEQVR4nGP4z++XbTYAAAAHSURBVMAAAAMBAQCPJ7A3AAAAAElFTkSuQmCC',
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAABUlEQVR4nGP4z++XbTYA'
      'AAAHSURBVMAAAAMBAQCPJ7A3AAAACXRFWHRrZXkAdmFsdWUEvgKEAAAAAElFTkSuQmCC',
    ]) {
      final png = base64Decode(encoded);
      expect(SelectedVideoFrame.fromMap(_preview()..['pngBytes'] = png).pngBytes, png);
    }
  });

  test('accepts still PNG with image data split across chunks', () {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAABUlEQVR4nGP4z++X'
      'bTYAAAAHSURBVMAAAAMBAQCPJ7A3AAAAAElFTkSuQmCC',
    );
    final frame = SelectedVideoFrame.fromMap(_preview()..['pngBytes'] = png);
    expect(frame.pngBytes, png);
  });
}
