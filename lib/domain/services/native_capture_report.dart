import 'dart:convert';

import '../entities/android_encoded_sample_inspection.dart';
import '../entities/camera_capture_profile.dart';
import '../entities/ios_capture_evidence.dart';
import '../entities/native_capture_cadence.dart';
import '../entities/native_presentation_time.dart';
import '../entities/recorded_video.dart';
import 'json_result_report.dart';

/// A portable debug snapshot of collected native metadata, not a speed result
/// or proof of sensor timing. The source clip may already have been discarded.
class NativeCaptureReport implements JsonResultReport {
  const NativeCaptureReport(this.clip);

  final RecordedVideo clip;

  bool get isAvailable =>
      clip.width > 0 && clip.height > 0 && clip.duration > Duration.zero &&
      (clip.nominalFps == null || (clip.nominalFps!.isFinite && clip.nominalFps! > 0)) &&
      _validEvidenceDomain;

  bool get _validEvidenceDomain {
    if (clip.platform == 'android') {
      return clip.iosCaptureEvidence == null &&
          (clip.encodedSampleInspection?.matchesDuration(clip.duration) ?? true);
    }
    if (clip.platform != 'ios' || clip.captureCadence != null ||
        clip.encodedSampleInspection != null) return false;
    final encoded = clip.iosCaptureEvidence?.encoded;
    return encoded == null || (encoded.width == clip.width && encoded.height == clip.height &&
        encoded.duration.matchesRounded(clip.duration));
  }

  @override
  String toJson() {
    if (!isAvailable) throw StateError('Invalid native capture evidence.');
    return jsonEncode({
      'schemaVersion': 1, 'reportType': 'debugNativeCapture',
      'experimental': true, 'physicalValidation': false,
      'platform': clip.platform,
      'container': _container(),
      'reportedCaptureProfile': _profile(clip.cameraProfile),
      'androidCaptureResults': _android(clip.captureCadence),
      'iosCaptureEvidence': _ios(clip.iosCaptureEvidence),
      if (clip.encodedSampleInspection case final evidence?)
        'androidEncodedSampleInspection': _androidEncoded(evidence),
    });
  }

  Map<String, Object?> _container() => {
    'width': clip.width, 'height': clip.height,
    'durationUs': clip.duration.inMicroseconds.toString(),
    'nominalFps': clip.nominalFps,
  };

  static Map<String, Object?>? _profile(CameraCaptureProfile profile) =>
      !profile.isCaptureCandidate ? null : {
        'width': profile.width, 'height': profile.height,
        'minimumFps': profile.minimumFps, 'maximumFps': profile.maximumFps,
        'highSpeedCandidate': profile.isHighSpeed,
        'declaredTimestampClock': profile.timestampClock.name,
      };

  static Map<String, Object?>? _android(NativeCaptureCadence? report) =>
      report == null ? null : {
        'source': 'camera2CaptureResult',
        'resultCount': report.resultCount.toString(),
        'validTimestampCount': report.validTimestampCount.toString(),
        'frameDiscontinuities': report.frameDiscontinuities.toString(),
        'nonIncreasingTimestamps': report.nonIncreasingTimestamps.toString(),
        'failedCaptures': report.failedCaptures.toString(),
        'lostBuffers': report.lostBuffers.toString(),
        'abortedSequences': report.abortedSequences.toString(),
        'adjacentIntervals': report.adjacentIntervals.toString(),
        'minimumIntervalNs': report.minimumIntervalNs?.toString(),
        'maximumIntervalNs': report.maximumIntervalNs?.toString(),
        'continuousElapsedNs': report.continuousElapsedNs?.toString(),
        'continuousResultOffsetsNs': report.continuousResultOffsetsNs
            ?.map((value) => value.toString()).toList(),
      };

  static Map<String, Object?> _androidEncoded(
    AndroidEncodedSampleInspection evidence,
  ) => {
    'source': AndroidEncodedSampleInspection.source,
    'sampleCount': evidence.sampleCount.toString(),
    'minimumPtsUs': evidence.minimumPtsUs.toString(),
    'maximumPtsUs': evidence.maximumPtsUs.toString(),
    'nonIncreasingTransitions': evidence.nonIncreasingTransitions.toString(),
  };

  static Map<String, Object?>? _ios(IosCaptureEvidence? report) =>
      report == null ? null : {
        'source': 'avFoundationDeliveredSamplePts',
        'nativeContractVersion': report.nativeContractVersion,
        'delivered': _delivered(report.delivered),
        'writer': _writer(report.writer, report.writerAcceptedPts),
        'encoded': _encoded(report.encoded),
      };

  static Map<String, Object?> _delivered(IosDeliveredSamples samples) => {
    'count': samples.count.toString(),
    'validCount': samples.validCount.toString(),
    'rejectedCount': samples.rejectedCount.toString(),
    'dropNotifications': samples.dropNotifications.toString(),
    'invalidIntervals': samples.invalidIntervals.toString(),
    'adjacentIntervals': samples.adjacentIntervals.toString(),
    'firstPts': _time(samples.firstPts), 'lastPts': _time(samples.lastPts),
    'minimumInterval': _time(samples.minimumInterval),
    'maximumInterval': _time(samples.maximumInterval),
    'continuousElapsed': _time(samples.continuousElapsed),
  };

  static Map<String, Object?> _writer(
    IosWriterSamples samples, List<NativePresentationTime>? sequence,
  ) => {
    'acceptedCount': samples.acceptedCount.toString(),
    'firstPts': _time(samples.firstPts), 'lastPts': _time(samples.lastPts),
    if (sequence != null) 'acceptedPts': sequence.map(_time).toList(),
  };

  static Map<String, Object?> _encoded(IosEncodedSamples samples) => {
    'sampleCount': samples.sampleCount.toString(),
    'width': samples.width, 'height': samples.height,
    'fileBytes': samples.fileBytes.toString(),
    'firstPts': _time(samples.firstPts), 'lastPts': _time(samples.lastPts),
    'duration': _time(samples.duration),
  };

  static List<Object>? _time(NativePresentationTime? time) =>
      time == null ? null : [time.value.toString(), time.timescale];
}
