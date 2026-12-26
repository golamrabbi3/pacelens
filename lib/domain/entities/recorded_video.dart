import 'camera_capture_profile.dart';
import 'ios_capture_evidence.dart';
import 'native_capture_cadence.dart';

class RecordedVideo {
  const RecordedVideo({
    required this.uri,
    required this.width,
    required this.height,
    required this.nominalFps,
    required this.duration,
    required this.platform,
    required this.cameraProfile,
    required this.motionScore,
    this.captureCadence,
    this.iosCaptureEvidence,
  });

  final Uri uri;
  final int width;
  final int height;
  /// Container metadata only; null when not reported.
  final double? nominalFps;
  final Duration duration;
  final String platform;
  final CameraCaptureProfile cameraProfile;
  /// Null when no motion/stability observation was made.
  final double? motionScore;
  final NativeCaptureCadence? captureCadence;
  final IosCaptureEvidence? iosCaptureEvidence;
}
