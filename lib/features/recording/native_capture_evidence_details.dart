import 'package:flutter/material.dart';

import '../../domain/entities/android_encoded_sample_inspection.dart';
import '../../domain/entities/ios_capture_evidence.dart';
import '../../domain/entities/native_capture_cadence.dart';
import '../../domain/entities/recorded_video.dart';

/// Displays only reported native evidence, never a derived sensor FPS.
class NativeCaptureEvidenceDetails extends StatelessWidget {
  const NativeCaptureEvidenceDetails({super.key, required this.clip});
  final RecordedVideo clip;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Container nominal FPS: ${clip.nominalFps?.toStringAsFixed(2) ?? 'unknown'}'),
      if (clip.platform == 'ios')
        _IosEvidenceDetails(evidence: clip.iosCaptureEvidence)
      else
        _AndroidEvidenceDetails(evidence: clip.captureCadence),
      if (clip.platform == 'android')
        _AndroidEncodedDetails(evidence: clip.encodedSampleInspection),
    ],
  );
}

class _AndroidEncodedDetails extends StatelessWidget {
  const _AndroidEncodedDetails({required this.evidence});
  final AndroidEncodedSampleInspection? evidence;

  @override
  Widget build(BuildContext context) {
    final report = evidence;
    if (report == null) return const Text('Compressed sample inspection unavailable.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Compressed video samples: ${report.sampleCount}'),
        Text('Compressed PTS range: ${report.minimumPtsUs}–${report.maximumPtsUs} µs'),
        Text('Non-increasing extractor transitions: ${report.nonIncreasingTransitions}'),
        const Text('Compressed PTS only; not decoded frames or sensor cadence.'),
      ],
    );
  }
}

class _AndroidEvidenceDetails extends StatelessWidget {
  const _AndroidEvidenceDetails({required this.evidence});
  final NativeCaptureCadence? evidence;

  @override
  Widget build(BuildContext context) {
    final report = evidence;
    if (report == null) return const Text('Camera result count: unknown');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Camera result count: ${report.resultCount}'),
        Text('Valid sensor timestamps: ${report.validTimestampCount}'),
        Text('Missing/invalid timestamps: ${report.missingOrInvalidTimestampCount}'),
        _AndroidFaultDetails(evidence: report),
        _AndroidIntervalDetails(evidence: report),
        const Text('Capture-result metadata only; not verified sensor or encoded FPS.'),
      ],
    );
  }
}

class _AndroidFaultDetails extends StatelessWidget {
  const _AndroidFaultDetails({required this.evidence});
  final NativeCaptureCadence evidence;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Frame-number discontinuities: ${evidence.frameDiscontinuities}'),
      Text('Non-increasing timestamps: ${evidence.nonIncreasingTimestamps}'),
      Text('Failed captures: ${evidence.failedCaptures}'),
      Text('Lost-buffer callbacks: ${evidence.lostBuffers} (not lost-frame count)'),
      Text('Aborted sequences: ${evidence.abortedSequences}'),
    ],
  );
}

class _AndroidIntervalDetails extends StatelessWidget {
  const _AndroidIntervalDetails({required this.evidence});
  final NativeCaptureCadence evidence;

  @override
  Widget build(BuildContext context) {
    final min = evidence.minimumIntervalNs;
    final max = evidence.maximumIntervalNs;
    final span = evidence.continuousElapsedNs;
    final rate = evidence.observedResultFps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Observed adjacent intervals: ${evidence.adjacentIntervals}'),
        Text(min == null || max == null ? 'Result interval range: unavailable' :
          'Result interval range: $min–$max ns'),
        Text(span == null ? 'Continuous result span: unavailable' :
          'Continuous result span: $span ns'),
        Text(rate == null ? 'Observed result rate: unavailable' :
          'Observed result rate: ${rate.toStringAsFixed(2)} results/s'),
      ],
    );
  }
}

class _IosEvidenceDetails extends StatelessWidget {
  const _IosEvidenceDetails({required this.evidence});
  final IosCaptureEvidence? evidence;

  @override
  Widget build(BuildContext context) {
    final report = evidence;
    if (report == null) return const Text('iOS capture evidence unavailable.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Delivered samples: ${report.delivered.count}'),
        Text('Writer-accepted samples: ${report.writer.acceptedCount}'),
        Text('Reconciled encoded samples: ${report.encoded.sampleCount}'),
        Text('Drop notifications: ${report.delivered.dropNotifications} (not lost-frame count)'),
        Text('Observed adjacent intervals: ${report.delivered.adjacentIntervals}'),
        _IosIntervalDetails(evidence: report),
        const Text('Not sensor cadence, decoded-frame index or physical accuracy.'),
      ],
    );
  }
}

class _IosIntervalDetails extends StatelessWidget {
  const _IosIntervalDetails({required this.evidence});
  final IosCaptureEvidence evidence;

  @override
  Widget build(BuildContext context) {
    final delivery = evidence.delivered;
    final min = delivery.minimumInterval;
    final max = delivery.maximumInterval;
    final span = delivery.continuousElapsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(min == null || max == null ? 'Delivered interval range: unavailable' :
          'Delivered interval range: ${min.value}/${min.timescale}–${max.value}/${max.timescale} s (exact PTS)'),
        Text(span == null ? 'Continuous delivered span: unavailable' :
          'Continuous delivered span: ${span.value}/${span.timescale} s (exact PTS)'),
      ],
    );
  }
}
