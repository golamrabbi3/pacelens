import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/platform/saved_result_file_exporter.dart';
import '../../domain/entities/preview_archive_plan.dart';
import '../../domain/entities/selected_video_frame.dart';
import '../../domain/services/preview_validation_report.dart';
import 'frame_preview_session.dart';

/// Debug-only private staging. The caller chooses an app-private cache parent
/// and explicitly requests transfer of the completed bundle separately.
class PreviewSceneBundleExporter {
  const PreviewSceneBundleExporter();

  Future<Directory> stage({
    required Directory parent,
    required PreviewValidationReport report,
    required FramePreviewSession session,
    required bool Function() shouldContinue,
    PreviewArchivePlan? archive,
  }) async {
    if (!kDebugMode || !shouldContinue()) throw StateError('Debug export unavailable.');
    final selected = archive ?? PreviewArchivePlan.select(report.plan);
    final directory = await parent.createTemp('pacelens-preview-');
    try {
      await _populate(directory, report, selected, session, shouldContinue);
      return directory;
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> _populate(Directory directory, PreviewValidationReport report,
      PreviewArchivePlan archive, FramePreviewSession session, bool Function() shouldContinue) async {
    final writer = _PreviewBundleWriter(directory, archive);
    final complete = await session.captureEvidencePreviews(
      report.plan, report.recheck, archive: archive,
      write: writer.write, shouldContinue: shouldContinue,
    );
    if (!complete || !writer.complete || !shouldContinue()) {
      throw StateError('Preview evidence changed or export was interrupted.');
    }
    await _writeReport(directory, report, archive);
    if (!shouldContinue()) throw StateError('Preview evidence changed.');
  }

  Future<void> _writeReport(Directory directory, PreviewValidationReport report,
      PreviewArchivePlan archive) async {
    final bytes = utf8.encode(report.toArchiveJson(archive));
    if (bytes.isEmpty || bytes.length > SavedResultFileExporter.maxBytes) {
      throw const FormatException('Debug report exceeds export budget.');
    }
    await File(p.join(directory.path, 'report.json')).writeAsBytes(bytes, flush: true);
  }
}

class _PreviewBundleWriter {
  _PreviewBundleWriter(this.directory, this.plan);

  final Directory directory;
  final PreviewArchivePlan plan;
  int _written = 0;

  bool get complete => _written == plan.frames.length;

  Future<void> write(SelectedVideoFrame frame) async {
    if (complete || frame.identity != plan.frames[_written]) {
      throw StateError('Unexpected preview evidence identity.');
    }
    final name = '${frame.timestamp.inMicroseconds}.png';
    await File(p.join(directory.path, name)).writeAsBytes(frame.pngBytes, flush: true);
    _written++;
  }
}
