import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/selected_video_frame_source.dart';
import '../../domain/services/video_timestamp_source.dart';
import 'ar_depth_platform.dart';
import 'high_speed_camera_platform.dart';
import 'native_video_inspector.dart';
import 'native_selected_video_frame_source.dart';
import 'native_video_timestamp_source.dart';

final highSpeedCameraPlatformProvider = Provider<HighSpeedCameraPlatform>((
  ref,
) {
  final platform = MethodChannelHighSpeedCameraPlatform();
  ref.onDispose(platform.dispose);
  return platform;
});

final nativeVideoInspectorProvider = Provider<NativeVideoInspector>((ref) {
  return MethodChannelNativeVideoInspector();
});

final arDepthPlatformProvider = Provider<ArDepthPlatform>((ref) {
  return MethodChannelArDepthPlatform();
});

final selectedVideoFrameSourceProvider = Provider<SelectedVideoFrameSource>((
  ref,
) {
  return NativeSelectedVideoFrameSource();
});

final videoTimestampSourceProvider = Provider<VideoTimestampSource>((ref) {
  return NativeVideoTimestampSource();
});
