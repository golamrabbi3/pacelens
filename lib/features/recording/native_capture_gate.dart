import 'package:flutter/foundation.dart';

import '../../domain/entities/camera_capture_profile.dart';

/// A debug entry point, not proof that native capture or timing is supported.
bool canOpenNativeCapture(
  Object? candidate, {
  TargetPlatform? platform,
  bool debugBuild = kDebugMode,
  bool web = kIsWeb,
}) {
  if (!debugBuild || web || candidate is! CameraCaptureProfile ||
      !candidate.isFixedRecordingCandidate) {
    return false;
  }
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.android => true,
    TargetPlatform.iOS => _isIosRecordingCandidate(candidate),
    _ => false,
  };
}

bool _isIosRecordingCandidate(CameraCaptureProfile profile) {
  final format = profile.nativeFormatId;
  return format != null && format.startsWith('ios-v1:') &&
      format.length > 'ios-v1:'.length &&
      profile.maximumFps <= 240 &&
      profile.width <= 4096 &&
      profile.height <= 4096;
}
