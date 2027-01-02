import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../history/saved_report_actions.dart';
import 'preview_suggestion_report.dart';

/// Explicit debug-only export, even when a measurement cannot be prepared.
class PreviewSuggestionReportActions extends StatelessWidget {
  const PreviewSuggestionReportActions({super.key, required this.report});

  final PreviewSuggestionReport? report;

  @override
  Widget build(BuildContext context) {
    final snapshot = report;
    if (!kDebugMode || snapshot == null) return const SizedBox.shrink();
    return SavedReportActions(
      report: snapshot,
      description: 'Export seeded suggestion attempts (debug only): '
          '${snapshot.attempts.length} retained, ${snapshot.omittedCount} omitted. '
          'Includes frame fingerprints, coordinates and timing, not images or a '
          'source path. Not a speed result, identity proof or human review log. '
          'Files over the 256 KiB limit can only be copied. Clipboard or destination may sync.',
    );
  }
}
