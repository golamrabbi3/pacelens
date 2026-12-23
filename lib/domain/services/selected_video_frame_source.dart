import '../entities/selected_video_frame.dart';

/// On-demand selected previews, separate from indexed sequential decoding.
abstract interface class SelectedVideoFrameSource {
  Future<bool> isSupported();

  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
  });
}
