/// Metadata-only sensor clock declaration, not observed timing stability.
enum CameraTimestampClock { unknown, androidRealtime }

class CameraCaptureProfile {
  const CameraCaptureProfile({
    required this.cameraId,
    required this.width,
    required this.height,
    required this.minimumFps,
    required this.maximumFps,
    required this.isHighSpeed,
    required this.supportsStableTimestamps,
    this.timestampClock = CameraTimestampClock.unknown,
    this.nativeFormatId,
  });

  final String cameraId;
  final int width;
  final int height;
  final double minimumFps;
  final double maximumFps;
  final bool isHighSpeed;
  final bool supportsStableTimestamps;
  final CameraTimestampClock timestampClock;
  /// Session-local native format selection token, not a persistent hardware ID.
  final String? nativeFormatId;

  bool get isCaptureCandidate =>
      cameraId.trim().isNotEmpty && cameraId != 'unknown' &&
      width > 0 && height > 0 &&
      minimumFps.isFinite && maximumFps.isFinite &&
      minimumFps > 0 && minimumFps <= maximumFps && maximumFps >= 60;

  bool get isUsable => isCaptureCandidate && supportsStableTimestamps;
  bool get hasFixedRate => minimumFps == maximumFps;
  bool get isFixedRecordingCandidate => isCaptureCandidate && hasFixedRate &&
      maximumFps <= 0x7fffffff && maximumFps == maximumFps.truncateToDouble();

  String get label => '${width}x$height @ ${maximumFps.toStringAsFixed(2)} FPS max';

  factory CameraCaptureProfile.fromMap(Map<Object?, Object?> map) {
    return CameraCaptureProfile(
      cameraId: map['cameraId'] is String ? map['cameraId']! as String : '',
      width: _dimension(map['width']),
      height: _dimension(map['height']),
      minimumFps: _number(map['minimumFps']),
      maximumFps: _number(map['maximumFps']),
      isHighSpeed: map['isHighSpeed'] == true,
      supportsStableTimestamps: map['supportsStableTimestamps'] == true,
      timestampClock: _clock(map['timestampClock']),
      nativeFormatId: _formatId(map['nativeFormatId']),
    );
  }

  static String? _formatId(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static double _number(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : 0;

  static int _dimension(Object? value) {
    final number = _number(value);
    if (number <= 0 || number > 0x7fffffff || number != number.truncate()) {
      return 0;
    }
    return number.toInt();
  }

  static CameraTimestampClock _clock(Object? value) =>
      value == CameraTimestampClock.androidRealtime.name
          ? CameraTimestampClock.androidRealtime : CameraTimestampClock.unknown;

  Map<String, Object?> toMap() {
    return {
      'cameraId': cameraId,
      'width': width,
      'height': height,
      'minimumFps': minimumFps,
      'maximumFps': maximumFps,
      'isHighSpeed': isHighSpeed,
      'supportsStableTimestamps': supportsStableTimestamps,
      'timestampClock': timestampClock.name,
      if (nativeFormatId != null) 'nativeFormatId': nativeFormatId,
    };
  }
}
