import 'package:flutter/material.dart';

import '../../domain/entities/frame_timing.dart';
import '../../domain/entities/live_guide_measurement.dart';

class LiveGuideEvidenceCard extends StatelessWidget {
  const LiveGuideEvidenceCard({super.key, required this.measurement});

  final LiveGuideMeasurement measurement;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Completed crossing evidence',
              style: Theme.of(context).textTheme.titleMedium),
            ..._metrics(),
            const Text('Motion observations and timing intervals are not verified '
                'sensor frames, object identity or accuracy.'),
          ],
        ),
      ),
    );
  }

  List<Widget> _metrics() => [
    _metric('Distance used', '${measurement.distanceMetres.toStringAsFixed(2)} m'),
    _metric('Crossing direction', _direction),
    _metric('Timing basis', _timingBasis),
    _metric('Motion observations', '${measurement.observationCount}'),
    _metric('Longest observation gap', _milliseconds(measurement.maximumObservationGap)),
    _metric('Entry / exit observation brackets',
      '${_milliseconds(measurement.entryBracket)} / ${_milliseconds(measurement.exitBracket)}'),
    _metric('Peak motion coverage', '${(measurement.peakCoverage * 100).toStringAsFixed(1)}%'),
  ];

  Widget _metric(String label, String value) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value),
  );

  String get _direction => switch (measurement.direction) {
    LiveSpeedDirection.leftToRight => 'Left to right',
    LiveSpeedDirection.rightToLeft => 'Right to left',
  };

  String get _timingBasis => switch (measurement.timingSource) {
    FrameTimestampSource.unknown => 'Unknown',
    FrameTimestampSource.previewArrival => 'Preview arrival (not sensor time)',
    FrameTimestampSource.sensorCapture => 'Reported sensor capture',
    FrameTimestampSource.videoPresentation => 'Video presentation',
  };

  String _milliseconds(Duration duration) =>
      '${(duration.inMicroseconds / 1000).toStringAsFixed(2)} ms';
}
