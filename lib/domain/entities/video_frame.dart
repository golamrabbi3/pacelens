import 'frame_timing.dart';
import 'local_video_stamp.dart';

class VideoFrame {
  const VideoFrame({
    required this.index,
    required this.timestamp,
    required this.width,
    required this.height,
    required this.imageHandle,
    this.timestampSource = FrameTimestampSource.unknown,
  });

  final int index;
  final Duration timestamp;
  final int width;
  final int height;
  final Object imageHandle;
  final FrameTimestampSource timestampSource;

  FrameTiming get timing => FrameTiming(
    index: index,
    timestamp: timestamp,
    source: timestampSource,
  );
}

class VideoMetadata {
  const VideoMetadata({
    required this.uri,
    required this.width,
    required this.height,
    required this.nominalFps,
    required this.duration,
    required this.hasStableTimestamps,
    required this.isLikelyReencoded,
    this.localSource,
  });

  final Uri uri;
  final int width;
  final int height;
  final double nominalFps;
  final Duration duration;
  final bool hasStableTimestamps;
  final bool isLikelyReencoded;
  final LocalVideoStamp? localSource;
}
