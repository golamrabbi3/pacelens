import 'package:flutter/material.dart';

import '../../domain/entities/ios_capture_evidence.dart';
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
        Text('Camera result count: ${clip.captureCadence?.resultCount ?? 'unknown'}'),
    ],
  );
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
