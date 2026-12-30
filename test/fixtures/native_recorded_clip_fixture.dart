import 'package:pacelens/domain/entities/android_encoded_sample_inspection.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/domain/entities/ios_capture_evidence.dart';
import 'package:pacelens/domain/entities/native_capture_cadence.dart';
import 'package:pacelens/domain/entities/recorded_video.dart';

/// Synthetic metadata only; no captured file.
RecordedVideo nativeRecordedClip({
  String platform = 'android', NativeCaptureCadence? cadence,
  IosCaptureEvidence? ios, double? nominalFps,
  AndroidEncodedSampleInspection? encoded,
}) => RecordedVideo(
  uri: Uri.file('/private/secret-native-clip.mp4'),
  width: 16, height: 8, nominalFps: nominalFps,
  duration: const Duration(microseconds: 33333),
  platform: platform,
  cameraProfile: const CameraCaptureProfile(
    cameraId: 'secret-camera-id',
    nativeFormatId: 'secret-native-format',
    width: 16, height: 8, minimumFps: 120, maximumFps: 120,
    isHighSpeed: true, supportsStableTimestamps: false,
  ),
  motionScore: null, captureCadence: cadence, iosCaptureEvidence: ios,
  encodedSampleInspection: encoded,
);
