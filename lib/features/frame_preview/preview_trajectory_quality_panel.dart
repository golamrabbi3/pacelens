import 'package:flutter/material.dart';

import '../../domain/services/preview_trajectory_quality.dart';
import 'frame_seek_controls.dart';

class PreviewTrajectoryQualityPanel extends StatelessWidget {
  const PreviewTrajectoryQualityPanel({super.key, required this.report});

  final PreviewTrajectoryQuality report;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Trajectory input checks', style: Theme.of(context).textTheme.titleMedium),
      Text('Retained ${report.retainedCount} of ${report.acceptedCount} accepted points'),
      Text('Retained sample candidates: ${report.retainedCount} of ${report.candidateCount}'),
      Text('Retained span: ${_ms(report.retainedSpanSeconds)} ms'),
      Text('Longest retained gap: ${_ms(report.longestGapSeconds)} ms'),
      Text('Projected sample step: ${(report.projectedSampleStepMetres * 1000).toStringAsFixed(2)} mm (calibration model only)'),
      ..._shapeMetrics(),
      ..._sensitivityMetrics(),
      if (report.excludedTimes.isNotEmpty) _excluded(),
      if (report.issues.isEmpty)
        const Text('No issues from these draft mathematical checks.')
      else
        ...report.issues.map((issue) => Text(_issueText(issue))),
      const Text('Candidate coverage and sample steps do not establish physical accuracy or tracking confidence.'),
    ],
  );

  List<Widget> _shapeMetrics() {
    final shape = report.shape;
    if (shape == null) return const [];
    return [
      Text('Maximum backtrack: ${_mm(shape.maximumBacktrackMetres)} mm'),
      Text('Perpendicular span: ${_mm(shape.perpendicularSpanMetres)} mm'),
      Text('Projected fit residual: ${_mm(shape.fitResidualMetres)} mm'),
    ];
  }

  List<Widget> _sensitivityMetrics() {
    final sensitivity = report.sensitivity;
    final factors = sensitivity.scaleFactors;
    final range = sensitivity.signedEndpointMetres;
    return [
      const Text('One-bin edit scenario (not an accuracy interval)'),
      Text('Calibration scale: ${factors.minimum.toStringAsFixed(3)}–${factors.maximum.toStringAsFixed(3)}× original'),
      Text('Invalid mapped calibration edits: ${sensitivity.invalidCalibrationEdits} of ${sensitivity.calibrationEdits}'),
      if (range != null)
        Text('Signed boundary displacement: ${_mm(range.minimum)} to ${_mm(range.maximum)} mm'),
      if (range == null) const Text('Boundary scenario unavailable: a selected boundary was excluded.'),
    ];
  }

  String _mm(double metres) => (metres * 1000).toStringAsFixed(2);

  String _ms(double seconds) => (seconds * 1000).toStringAsFixed(3);

  Widget _excluded() {
    final labels = report.excludedTimes.take(5).map(previewTimeLabel).join(', ');
    final more = report.excludedTimes.length - 5;
    final suffix = more > 0 ? ' (+$more more)' : '';
    return Text('Filter excluded times: $labels ms$suffix. Saved annotations unchanged.');
  }

  String _issueText(PreviewQualityIssue issue) => switch (issue) {
    PreviewQualityIssue.tooFewRetained => 'Too few retained points. Review and add more accepted points.',
    PreviewQualityIssue.tooShort => 'Retained time span is too short.',
    PreviewQualityIssue.boundaryRejected => 'A selected measurement boundary was excluded. Review the boundary points.',
    PreviewQualityIssue.longGap => 'A retained sample gap exceeds 100 ms. Review missing points.',
    PreviewQualityIssue.insufficientDisplacement => 'Projected movement is too small relative to the preview sample grid.',
    PreviewQualityIssue.directionReversal => 'Retained points substantially reverse direction. Review identity or motion direction.',
    PreviewQualityIssue.sidewaysDeviation => 'Retained points deviate sideways from the calibration direction.',
    PreviewQualityIssue.highFitResidual => 'Retained projected points deviate from a constant-speed fit. Review points or changing motion.',
  };
}
