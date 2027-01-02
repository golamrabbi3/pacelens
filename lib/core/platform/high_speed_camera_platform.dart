import 'dart:async';

import 'package:flutter/services.dart';

import '../../domain/entities/android_encoded_sample_inspection.dart';
import '../../domain/entities/camera_capture_profile.dart';
import '../../domain/entities/ios_capture_evidence.dart';
import '../../domain/entities/native_capture_cadence.dart';
import '../../domain/entities/recorded_video.dart';

enum CameraStatusKind {
  idle,
  initializing,
  ready,
  recording,
  warning,
  unsupported,
  error,
}

class CameraStatus {
  const CameraStatus({
    required this.kind,
    required this.message,
    this.motionScore = 0,
  });

  final CameraStatusKind kind;
  final String message;
  final double motionScore;

  factory CameraStatus.fromMap(Map<Object?, Object?> map) {
    return CameraStatus(
      kind: CameraStatusKind.values.firstWhere(
        (kind) => kind.name == map['kind'],
        orElse: () => CameraStatusKind.error,
      ),
      message: map['message']?.toString() ?? '',
      motionScore: (map['motionScore'] as num?)?.toDouble() ?? 0,
    );
  }
}

abstract interface class HighSpeedCameraPlatform {
  Future<List<CameraCaptureProfile>> getSupportedProfiles();

  Future<void> initialize(CameraCaptureProfile profile);

  Future<void> startRecording();

  Future<RecordedVideo> stopRecording();

  Stream<CameraStatus> watchStatus();

  Future<void> dispose();
}

class MethodChannelHighSpeedCameraPlatform implements HighSpeedCameraPlatform {
  MethodChannelHighSpeedCameraPlatform({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ?? const MethodChannel('pacelens/high_speed_camera'),
       _eventChannel =
           eventChannel ??
           const EventChannel('pacelens/high_speed_camera/status');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  @override
  Future<List<CameraCaptureProfile>> getSupportedProfiles() async {
    final result = await _methodChannel.invokeListMethod<Object?>(
      'getSupportedProfiles',
    );
    return _captureCandidates(result ?? const <Object?>[]);
  }

  @override
  Future<void> initialize(CameraCaptureProfile profile) {
    return _methodChannel.invokeMethod<void>('initialize', profile.toMap());
  }

  @override
  Future<void> startRecording() {
    return _methodChannel.invokeMethod<void>('startRecording');
  }

  @override
  Future<RecordedVideo> stopRecording() async {
    final map = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'stopRecording',
    );
    if (map == null) {
      throw PlatformException(
        code: 'NO_RECORDING',
        message: 'No recorded video was returned by the native layer.',
      );
    }
    return _recordedVideoFromMap(map);
  }

  RecordedVideo _recordedVideoFromMap(Map<Object?, Object?> map) {
    return RecordedVideo(
      uri: _localRecordingUri(map['uri']),
      width: _recordingDimension(map['width']),
      height: _recordingDimension(map['height']),
      nominalFps: _optionalObservation(map['nominalFps'], allowZero: false),
      duration: _recordingDuration(map),
      platform: map['platform']?.toString() ?? 'unknown',
      cameraProfile: CameraCaptureProfile.fromMap(
        (map['cameraProfile'] as Map<Object?, Object?>?) ?? const {},
      ),
      captureCadence: _parseCaptureCadence(map['captureCadence']),
      iosCaptureEvidence: _parseIosCaptureEvidence(map),
      encodedSampleInspection: _parseEncodedSampleInspection(map),
      motionScore: _optionalObservation(map['motionScore'], allowZero: true),
    );
  }

  @override
  Stream<CameraStatus> watchStatus() {
    return _eventChannel.receiveBroadcastStream().map((event) {
      if (event is Map<Object?, Object?>) {
        return CameraStatus.fromMap(event);
      }
      return CameraStatus(
        kind: CameraStatusKind.error,
        message: event.toString(),
      );
    });
  }

  @override
  Future<void> dispose() {
    return _methodChannel.invokeMethod<void>('dispose');
  }
}

Uri _localRecordingUri(Object? value) {
  final uri = value is String ? Uri.tryParse(value) : null;
  if (uri == null || !{'file', 'content'}.contains(uri.scheme) ||
      uri.path.isEmpty) {
    throw const FormatException('Invalid local recording URI.');
  }
  return uri;
}

int _recordingDimension(Object? value) {
  if (value is! int || value <= 0) {
    throw const FormatException('Invalid native recording dimension.');
  }
  return value;
}

Duration _recordingDuration(Map<Object?, Object?> map) {
  if (map.containsKey('durationUs')) {
    final value = map['durationUs'];
    if (value is! int || value <= 0) {
      throw const FormatException('Invalid native recording duration.');
    }
    return Duration(microseconds: value);
  }
  final value = map['durationMs'];
  if (value is! int || value <= 0) {
    throw const FormatException('Invalid native recording duration.');
  }
  return Duration(milliseconds: value);
}

double? _optionalObservation(Object? value, {required bool allowZero}) {
  if (value == null) return null;
  if (value is! num || !value.isFinite || value < 0) {
    throw const FormatException('Invalid native recording observation.');
  }
  return value == 0 && !allowZero ? null : value.toDouble();
}

NativeCaptureCadence? _parseCaptureCadence(Object? value) {
  if (value == null) return null;
  if (value is! Map<Object?, Object?>) {
    throw const FormatException('Invalid capture cadence payload.');
  }
  return NativeCaptureCadence.fromMap(value);
}

AndroidEncodedSampleInspection? _parseEncodedSampleInspection(
  Map<Object?, Object?> map,
) {
  if (!map.containsKey('encodedSampleInspection')) return null;
  final raw = map['encodedSampleInspection'];
  if (raw is! Map<Object?, Object?> || map['platform'] != 'android' ||
      map['iosCaptureEvidence'] != null || map['durationUs'] is! int) {
    throw const FormatException('Invalid Android sample evidence envelope.');
  }
  return AndroidEncodedSampleInspection.fromMap(
    raw, duration: _recordingDuration(map),
  );
}

IosCaptureEvidence? _parseIosCaptureEvidence(Map<Object?, Object?> map) {
  if (!map.containsKey('iosCaptureEvidence')) return null;
  final raw = map['iosCaptureEvidence'];
  if (raw is! Map<Object?, Object?> || map['platform'] != 'ios' ||
      map['captureCadence'] != null || map['durationUs'] is! int) {
    throw const FormatException('Invalid iOS recording evidence envelope.');
  }
  final evidence = IosCaptureEvidence.fromMap(raw);
  if (evidence.encoded.width != _recordingDimension(map['width']) ||
      evidence.encoded.height != _recordingDimension(map['height']) ||
      !evidence.encoded.duration.matchesRounded(_recordingDuration(map))) {
    throw const FormatException('Contradictory iOS recording metadata.');
  }
  return evidence;
}

List<CameraCaptureProfile> _captureCandidates(List<Object?> result) {
  final unique = <(String, int, int, double, double, bool, CameraTimestampClock, String?)>{};
  final profiles = result.whereType<Map<Object?, Object?>>().map(
    // A capability query cannot verify stable sensor timestamps.
    (map) => CameraCaptureProfile.fromMap({...map, 'supportsStableTimestamps': false}),
  ).where((profile) => profile.isCaptureCandidate);
  return profiles.where((profile) => unique.add(_profileKey(profile))).toList()
    ..sort(_profileSort);
}

(String, int, int, double, double, bool, CameraTimestampClock, String?) _profileKey(
  CameraCaptureProfile profile,
) => (profile.cameraId, profile.width, profile.height, profile.minimumFps,
      profile.maximumFps, profile.isHighSpeed, profile.timestampClock, profile.nativeFormatId);

int _profileSort(CameraCaptureProfile a, CameraCaptureProfile b) {
  final aScore = _profileScore(a);
  final bScore = _profileScore(b);
  if (aScore != bScore) return bScore.compareTo(aScore);
  final byMaximum = b.maximumFps.compareTo(a.maximumFps);
  if (byMaximum != 0) return byMaximum;
  return b.minimumFps.compareTo(a.minimumFps);
}

int _profileScore(CameraCaptureProfile profile) {
  final fpsScore = profile.maximumFps >= 240
      ? 600
      : profile.maximumFps >= 120
      ? 400
      : profile.maximumFps >= 60
      ? 200
      : 0;
  final resolutionScore = profile.width >= 1920 && profile.height >= 1080
      ? 90
      : profile.width >= 1280 && profile.height >= 720
      ? 70
      : 10;
  final highSpeedScore = profile.isHighSpeed ? 20 : 0;
  final timestampScore = profile.supportsStableTimestamps ? 20 : -100;
  return fpsScore + resolutionScore + highSpeedScore + timestampScore;
}
