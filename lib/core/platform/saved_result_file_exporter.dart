import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;

import '../../domain/services/json_result_report.dart';

enum SavedReportExportOutcome { saved, cancelled }

class SavedResultFileExporter {
  const SavedResultFileExporter({
    MethodChannel channel = const MethodChannel('pacelens/report_export'),
  }) : _channel = channel;

  static const maxBytes = 256 * 1024;
  final MethodChannel _channel;

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<SavedReportExportOutcome> save(JsonResultReport report) async {
    if (!isSupported) throw UnsupportedError('File export is unavailable.');
    final bytes = Uint8List.fromList(utf8.encode(report.toJson()));
    if (bytes.isEmpty) throw StateError('Empty report.');
    if (bytes.length > maxBytes) throw const FormatException('Report too large.');
    final saved = await _channel.invokeMethod<bool>('saveJsonReport', bytes);
    if (saved == null) throw StateError('Missing export outcome.');
    return saved
        ? SavedReportExportOutcome.saved
        : SavedReportExportOutcome.cancelled;
  }
}
