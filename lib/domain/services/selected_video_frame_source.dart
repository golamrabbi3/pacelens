import '../entities/native_presentation_time.dart';
import '../entities/selected_video_frame.dart';

/// On-demand selected previews, separate from indexed sequential decoding.
///
/// A free seek is a target, not an observation timestamp. Android selects
/// the first decoder output at or after it; iOS uses AVFoundation. When
/// nativeTime is supplied, the native source requires an equal returned
/// rational presentation time. Always use the actual time for display;
/// physical timing validation is a separate concern.
abstract interface class SelectedVideoFrameSource {
  Future<bool> isSupported();

  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  });
}
