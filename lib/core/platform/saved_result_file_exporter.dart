import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kDebugMode, kIsWeb;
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

  // Clip export remains a debug-only mobile operation.
  static bool get supportsNativeDebugClip => kDebugMode && isSupported;

  static bool get supportsDebugPreviewArchive =>
      kDebugMode && isSupported;

  Future<SavedReportExportOutcome> save(JsonResultReport report) async {
    if (!isSupported) throw UnsupportedError('File export is unavailable.');
    final bytes = Uint8List.fromList(utf8.encode(report.toJson()));
    if (bytes.isEmpty) throw StateError('Empty report.');
    if (bytes.length > maxBytes) throw const FormatException('Report too large.');
    return _save('saveJsonReport', bytes);
  }

  Future<SavedReportExportOutcome> saveNativeDebugClip(Uri uri) async {
    if (!supportsNativeDebugClip) throw UnsupportedError('Clip export unavailable.');
    if (!_isLocalFile(uri)) {
      throw const FormatException('Invalid local clip URI.');
    }
    // Native code checks the exact current owner; no video bytes cross this channel.
    return _save('saveNativeDebugClip', uri.toString());
  }

  /// Must complete before the first real Android staging operation in a process.
  Future<void> recoverDebugPreviewCache() async {
    if (!supportsDebugPreviewArchive) {
      throw UnsupportedError('Preview cache recovery unavailable.');
    }
    // iOS native recovery is not wired yet.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final recovered = await _channel.invokeMethod<bool>('recoverDebugPreviewCache');
    if (recovered != true) throw StateError('Preview cache recovery failed.');
  }

  Future<SavedReportExportOutcome> saveDebugPreviewArchive(Uri uri) async {
    if (!supportsDebugPreviewArchive) {
      throw UnsupportedError('Preview archive export unavailable.');
    }
    if (!_isLocalFile(uri)) {
      throw const FormatException('Invalid local archive URI.');
    }
    return _save('saveDebugPreviewArchive', uri.toString());
  }

  bool _isLocalFile(Uri uri) =>
      uri.scheme == 'file' && uri.host.isEmpty && uri.path.startsWith('/') &&
      !uri.hasQuery && !uri.hasFragment;

  Future<SavedReportExportOutcome> _save(String method, Object arguments) async {
    final saved = await _channel.invokeMethod<bool>(method, arguments);
    if (saved == null) throw StateError('Missing export outcome.');
    return saved
        ? SavedReportExportOutcome.saved
        : SavedReportExportOutcome.cancelled;
  }
}
