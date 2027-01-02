import 'package:flutter/material.dart';

import '../../domain/services/preview_template_tracker.dart';

/// Displays only the original suggestion evidence, even after a manual edit.
class PreviewAppearanceEvidencePanel extends StatelessWidget {
  const PreviewAppearanceEvidencePanel({super.key, required this.evidence});

  final PreviewReciprocalEvidence evidence;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Original patch suggestion (scores are not identity confidence).'),
      _scores('Forward', evidence.forwardCorrelation, evidence.forwardMargin),
      _scores('Reverse', evidence.reverseCorrelation, evidence.reverseMargin),
      Text('Return offset: ${evidence.reverseResidualPixels.toStringAsFixed(2)} preview px'),
    ],
  );

  Widget _scores(String label, double correlation, double margin) => Text(
    '$label correlation: ${correlation.toStringAsFixed(3)}; '
    'peak margin: ${margin.toStringAsFixed(3)}',
  );
}
