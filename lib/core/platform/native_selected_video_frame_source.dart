import 'package:flutter/services.dart';

import '../../domain/entities/selected_video_frame.dart';
import '../../domain/services/selected_video_frame_source.dart';

class NativeSelectedVideoFrameSource implements SelectedVideoFrameSource {
  NativeSelectedVideoFrameSource({MethodChannel? methodChannel})
    : _channel = methodChannel ?? const MethodChannel('pacelens/video_preview');

  final MethodChannel _channel;

  @override
  Future<bool> isSupported() async {
    try {
      return await _channel.invokeMethod<bool>('isSupported') == true;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
  }) async {
    _validateRequest(videoUri, timestamp);
    final map = await _channel.invokeMapMethod<Object?, Object?>('frameAt', {
      'uri': videoUri.toString(),
      'timestampUs': timestamp.inMicroseconds,
    });
    if (map == null) {
      throw const FormatException('Native frame preview is missing.');
    }
    return SelectedVideoFrame.fromMap(map);
  }

  void _validateRequest(Uri uri, Duration timestamp) {
    if (uri.scheme != 'file' ||
        uri.host.isNotEmpty ||
        !uri.path.startsWith('/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(uri, 'videoUri', 'Local file URI required.');
    }
    if (timestamp.isNegative) {
      throw ArgumentError.value(timestamp, 'timestamp', 'Must be nonnegative.');
    }
  }
}
