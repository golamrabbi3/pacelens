import 'package:flutter/services.dart';

import '../../domain/entities/video_timestamp_index.dart';
import '../../domain/services/video_timestamp_source.dart';
import 'local_video_uri.dart';

class NativeVideoTimestampSource implements VideoTimestampSource {
  NativeVideoTimestampSource({MethodChannel? methodChannel})
    : _channel = methodChannel ?? const MethodChannel('pacelens/video_preview');

  final MethodChannel _channel;

  @override
  Future<VideoTimestampIndex> load({
    required Uri videoUri,
    required Duration duration,
  }) async {
    if (!isLocalPreviewVideo(videoUri) || duration <= Duration.zero) {
      throw ArgumentError('A local video with positive duration is required.');
    }
    final map = await _channel.invokeMapMethod<Object?, Object?>(
      'timestampIndex',
      {'uri': videoUri.toString()},
    );
    if (map == null) {
      throw const FormatException('Native sample timestamp index is missing.');
    }
    return VideoTimestampIndex.fromMap(map, duration: duration);
  }
}
