import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/entities/recorded_video.dart';
import '../../domain/services/native_capture_report.dart';
import '../history/saved_report_actions.dart';

/// Only current collected debug clips offer a portable metadata snapshot.
class NativeCaptureReportActions extends StatelessWidget {
  const NativeCaptureReportActions({
    super.key, required this.clip, required this.enabled,
  });

  final RecordedVideo clip;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final report = NativeCaptureReport(clip);
    if (!kDebugMode || !enabled || !report.isAvailable) return const SizedBox.shrink();
    return SavedReportActions(
      report: report,
      description: 'Export debug capture metadata, not video or a speed result. '
          'Includes native timing evidence, but no source path or camera identifier. '
          'Clipboard or destination may sync.',
    );
  }
}
