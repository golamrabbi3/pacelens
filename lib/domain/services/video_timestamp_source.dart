import '../entities/video_timestamp_index.dart';

abstract interface class VideoTimestampSource {
  /// Returns all bounded compressed-sample PTS candidates, or fails explicitly.
  Future<VideoTimestampIndex> load({
    required Uri videoUri,
    required Duration duration,
  });
}
