import 'package:flutter/services.dart';

import '../../domain/entities/local_video_stamp.dart';
import '../../domain/entities/video_inspection_result.dart';
import 'local_video_stamp_reader.dart';
import 'local_video_uri.dart';

abstract interface class NativeVideoInspector {
  Future<VideoInspectionResult> inspect(Uri uri);
}

class MethodChannelNativeVideoInspector implements NativeVideoInspector {
  MethodChannelNativeVideoInspector({
    MethodChannel? methodChannel,
    LocalVideoStampReader? stampReader,
  }) : _methodChannel =
          methodChannel ?? const MethodChannel('pacelens/video_inspector'),
      _stampReader = stampReader ?? readLocalVideoStamp;

  final MethodChannel _methodChannel;
  final LocalVideoStampReader _stampReader;

  @override
  Future<VideoInspectionResult> inspect(Uri uri) async {
    final stamp = isLocalPreviewVideo(uri) ? await _stampReader(uri) : null;
    final map = await _inspectMap(uri);
    if (stamp != null) await requireLocalVideoStamp(uri, stamp, _stampReader);
    final result = VideoInspectionResult.fromMap(map, localSource: stamp);
    if (result.metadata.uri != uri) {
      throw const FormatException('Native metadata refers to a different video.');
    }
    return result;
  }

  Future<Map<Object?, Object?>> _inspectMap(Uri uri) async {
    final map = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'inspectVideo',
      {'uri': uri.toString()},
    );
    if (map == null) {
      throw PlatformException(
        code: 'NO_METADATA',
        message: 'The native layer returned no video metadata.',
      );
    }
    return map;
  }
}
