import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show MethodCall, MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/saved_result_file_exporter.dart';
import 'package:pacelens/domain/services/live_guide_result_report.dart';
import 'package:pacelens/domain/services/saved_result_report.dart';

import '../fixtures/live_guide_result_fixture.dart';
import '../fixtures/saved_result_fixture.dart';

const _channel = MethodChannel('pacelens/report_export');
const _exporter = SavedResultFileExporter();
final _report = SavedResultReport(savedResult(warnings: ['Unicode: বাংলা']));

void _mock(Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    _mock(null);
  });

  test('exports exact UTF-8 report with no source location field', () async {
    _mock((call) async {
      expect(call.method, 'saveJsonReport');
      final json = utf8.decode(call.arguments as Uint8List);
      expect(json, _report.toJson());
      expect(json, isNot(contains('/private/user')));
      return true;
    });
    expect(await _exporter.save(_report), SavedReportExportOutcome.saved);
  });

  test('cancellation is distinct from success', () async {
    _mock((_) async => false);
    expect(await _exporter.save(_report), SavedReportExportOutcome.cancelled);
  });

  test('missing or failed outcome cannot be reported as saved', () async {
    _mock((_) async => null);
    await expectLater(_exporter.save(_report), throwsStateError);
    _mock((_) async => throw PlatformException(code: 'WRITE_FAILED'));
    await expectLater(_exporter.save(_report), throwsA(isA<PlatformException>()));
  });

  test('rejects oversized UTF-8 reports before opening picker', () async {
    _mock((_) async => fail('Must not invoke picker'));
    final warning = List.filled(SavedResultFileExporter.maxBytes ~/ 2, 'ব').join();
    final report = SavedResultReport(savedResult(warnings: [warning]));
    await expectLater(_exporter.save(report), throwsFormatException);
  });

  test('iOS uses the same exact byte payload and cancellation contract', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(SavedResultFileExporter.isSupported, isTrue);
    _mock((call) async {
      expect(call.method, 'saveJsonReport');
      expect(utf8.decode(call.arguments as Uint8List), _report.toJson());
      return false;
    });
    expect(await _exporter.save(_report), SavedReportExportOutcome.cancelled);
  });

  test('both mobile platforms export the exact live report UTF-8 payload', () async {
    final report = LiveGuideResultReport(liveResult(warnings: ['Unicode: বাংলা']));
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      _mock((call) async {
        expect(call.method, 'saveJsonReport');
        expect(utf8.decode(call.arguments as Uint8List), report.toJson());
        return true;
      });
      expect(await _exporter.save(report), SavedReportExportOutcome.saved);
    }
  });

  test('invalid live report cannot open a picker', () async {
    _mock((_) async => fail('Must not invoke picker'));
    final report = LiveGuideResultReport(liveResult(id: ' '));
    await expectLater(_exporter.save(report), throwsStateError);
  });

  test('debug Android clip export sends only exact URI and reports cancellation', () async {
    final uri = Uri.file('/cache/pacelens-capture-test.mp4');
    _mock((call) async {
      expect(call.method, 'saveNativeDebugClip');
      expect(call.arguments, uri.toString());
      return false;
    });
    expect(SavedResultFileExporter.supportsNativeDebugClip, isTrue);
    expect(await _exporter.saveNativeDebugClip(uri), SavedReportExportOutcome.cancelled);
    _mock((_) async => true);
    expect(await _exporter.saveNativeDebugClip(uri), SavedReportExportOutcome.saved);
  });

  test('debug iOS clip export sends only exact local URI and awaits native acknowledgement', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final uri = Uri.file('/private/cache/clip with space.mp4');
    expect(SavedResultFileExporter.supportsNativeDebugClip, isTrue);
    _mock((call) async {
      expect(call.method, 'saveNativeDebugClip');
      expect(call.arguments, uri.toString());
      return true;
    });
    expect(await _exporter.saveNativeDebugClip(uri), SavedReportExportOutcome.saved);
    _mock((_) async => false);
    expect(await _exporter.saveNativeDebugClip(uri), SavedReportExportOutcome.cancelled);
    _mock((_) async => throw PlatformException(code: 'CLIP_EXPORT_CLEANUP_FAILED'));
    await expectLater(_exporter.saveNativeDebugClip(uri), throwsA(isA<PlatformException>()));
  });

  test('clip export rejects missing or failed native acknowledgement', () async {
    final uri = Uri.file('/cache/clip.mp4');
    _mock((_) async => null);
    await expectLater(_exporter.saveNativeDebugClip(uri), throwsStateError);
    _mock((_) async => throw PlatformException(code: 'WRITE_FAILED'));
    await expectLater(_exporter.saveNativeDebugClip(uri), throwsA(isA<PlatformException>()));
  });

  test('invalid and unsupported clip export never open a picker', () async {
    _mock((_) async => fail('Must not invoke picker'));
    for (final uri in [
      Uri.parse('content://media/clip.mp4'), Uri.parse('file://remote/clip.mp4'),
      Uri.parse('file:///clip.mp4?x=y'), Uri.parse('file:///clip.mp4#x'),
      Uri.parse('clip.mp4'),
    ]) {
      await expectLater(_exporter.saveNativeDebugClip(uri), throwsFormatException);
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await expectLater(_exporter.saveNativeDebugClip(Uri.parse('file://remote/clip.mp4')), throwsFormatException);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(SavedResultFileExporter.supportsNativeDebugClip, isFalse);
    await expectLater(_exporter.saveNativeDebugClip(Uri.file('/clip.mp4')), throwsUnsupportedError);
  });

  test('debug archive passes URI only and preserves native outcome', () async {
    final uri = Uri.file('/cache/pacelens-preview-test/transfer-test/PaceLens-preview.tar');
    _mock((call) async {
      expect(call.method, 'saveDebugPreviewArchive');
      expect(call.arguments, uri.toString());
      return false;
    });
    expect(SavedResultFileExporter.supportsDebugPreviewArchive, isTrue);
    expect(await _exporter.saveDebugPreviewArchive(uri), SavedReportExportOutcome.cancelled);
    _mock((_) async => true);
    expect(await _exporter.saveDebugPreviewArchive(uri), SavedReportExportOutcome.saved);
  });

  test('iOS debug archive uses the same URI-only channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final uri = Uri.file('/private/cache/pacelens-preview-test/transfer-test/PaceLens-preview.tar');
    _mock((call) async {
      expect(call.method, 'saveDebugPreviewArchive');
      expect(call.arguments, uri.toString());
      return true;
    });
    expect(SavedResultFileExporter.supportsDebugPreviewArchive, isTrue);
    expect(await _exporter.saveDebugPreviewArchive(uri), SavedReportExportOutcome.saved);
  });

  test('archive rejects nonlocal URI and unsupported desktop transport', () async {
    _mock((_) async => fail('Must not invoke picker'));
    await expectLater(_exporter.saveDebugPreviewArchive(Uri.parse('file://remote/archive.tar')),
        throwsFormatException);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(SavedResultFileExporter.supportsDebugPreviewArchive, isFalse);
    await expectLater(_exporter.saveDebugPreviewArchive(Uri.file('/archive.tar')),
        throwsUnsupportedError);
  });

  test('Android recovery requires affirmative native acknowledgement', () async {
    _mock((call) async {
      expect(call.method, 'recoverDebugPreviewCache');
      expect(call.arguments, isNull);
      return true;
    });
    await _exporter.recoverDebugPreviewCache();
    _mock((_) async => false);
    await expectLater(_exporter.recoverDebugPreviewCache(), throwsStateError);
    _mock((_) async => null);
    await expectLater(_exporter.recoverDebugPreviewCache(), throwsStateError);
  });

  test('iOS recovery requires native acknowledgement without a caller path', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    _mock((call) async {
      expect(call.method, 'recoverDebugPreviewCache');
      expect(call.arguments, isNull);
      return true;
    });
    await _exporter.recoverDebugPreviewCache();
    _mock((_) async => throw PlatformException(code: 'PREVIEW_CACHE_RECOVERY_FAILED'));
    await expectLater(_exporter.recoverDebugPreviewCache(), throwsA(isA<PlatformException>()));
  });

  test('unsupported platform does not invoke native channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    _mock((_) async => fail('Must not invoke picker'));
    expect(SavedResultFileExporter.isSupported, isFalse);
    await expectLater(_exporter.save(_report), throwsUnsupportedError);
  });
}
