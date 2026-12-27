import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_capture_cadence.dart';
import 'package:pacelens/domain/services/native_capture_report.dart';
import 'package:pacelens/features/recording/native_capture_report_actions.dart';

import '../fixtures/native_capture_cadence_fixture.dart';
import '../fixtures/native_recorded_clip_fixture.dart';

const _channel = MethodChannel('pacelens/report_export');
final _clip = nativeRecordedClip(
  cadence: NativeCaptureCadence.fromMap(androidCaptureCadenceFixture),
);

void _mock(MethodChannel channel, Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);
}

Widget _actions({required bool enabled}) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(
    child: NativeCaptureReportActions(clip: _clip, enabled: enabled),
  )),
);

Future<void> _tap(WidgetTester tester, String title) async {
  await tester.ensureVisible(find.text(title));
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    _mock(_channel, null);
    _mock(SystemChannels.platform, null);
  });

  testWidgets('only enabled collected evidence offers explicit copy and file actions', (tester) async {
    String? copied;
    String? exported;
    _mock(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    _mock(_channel, (call) async {
      expect(call.method, 'saveJsonReport');
      exported = utf8.decode(call.arguments as Uint8List);
      return true;
    });
    await tester.pumpWidget(_actions(enabled: false));
    expect(find.text('Copy JSON report'), findsNothing);
    expect(find.text('Save JSON file'), findsNothing);
    await tester.pumpWidget(_actions(enabled: true));
    expect(copied, isNull);
    expect(exported, isNull);
    await _tap(tester, 'Copy JSON report');
    await _tap(tester, 'Save JSON file');
    final expected = NativeCaptureReport(_clip).toJson();
    expect(copied, expected);
    expect(exported, expected);
  });
}
