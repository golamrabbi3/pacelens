import 'package:flutter/services.dart';

import '../../domain/entities/native_presentation_time.dart';
import '../../domain/entities/selected_video_frame.dart';
import '../../domain/services/selected_video_frame_source.dart';
import 'local_video_uri.dart';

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
    NativePresentationTime? nativeTime,
  }) async {
    _validateRequest(videoUri, timestamp);
    if (nativeTime != null && !nativeTime.matchesRounded(timestamp)) {
      throw ArgumentError('Native time does not match the requested time.');
    }
    final frame = await _requestFrame(videoUri, timestamp, nativeTime);
    if (nativeTime != null &&
        (frame.timestamp != timestamp || frame.nativeTime != nativeTime)) {
      throw PlatformException(code: 'FRAME_NOT_EXACT');
    }
    return frame;
  }

  Future<SelectedVideoFrame> _requestFrame(
    Uri videoUri, Duration timestamp, NativePresentationTime? nativeTime,
  ) async {
    final map = await _channel.invokeMapMethod<Object?, Object?>('frameAt', {
      'uri': videoUri.toString(),
      'timestampUs': timestamp.inMicroseconds,
      if (nativeTime != null) 'nativeTime': nativeTime.toPayload(),
    });
    if (map == null) {
      throw const FormatException('Native frame preview is missing.');
    }
    return SelectedVideoFrame.fromMap(map);
  }

  void _validateRequest(Uri uri, Duration timestamp) {
    if (!isLocalPreviewVideo(uri)) {
      throw ArgumentError.value(uri, 'videoUri', 'Local file URI required.');
    }
    if (timestamp.isNegative) {
      throw ArgumentError.value(timestamp, 'timestamp', 'Must be nonnegative.');
    }
  }
}
