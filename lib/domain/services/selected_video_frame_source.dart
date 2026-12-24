import '../entities/native_presentation_time.dart';
import '../entities/selected_video_frame.dart';

/// On-demand selected previews, separate from indexed sequential decoding.
///
/// The requested time is a seek target, not an observation timestamp. Android
/// selects the first decoder output at or after the target, while iOS uses
/// AVFoundation's frame-accurate image generation. Always use the returned
/// actual time for display; physical timing validation is a separate concern.
abstract interface class SelectedVideoFrameSource {
  Future<bool> isSupported();

  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  });
}
