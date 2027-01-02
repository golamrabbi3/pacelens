import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_attempt.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_report.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_report_actions.dart';

import '../fixtures/preview_suggestion_report_fixture.dart';

const _channel = MethodChannel('pacelens/report_export');

void _mock(MethodChannel channel, Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);
}

Widget _actions(PreviewSuggestionReport? report) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(
    child: PreviewSuggestionReportActions(report: report),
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

  testWidgets('failed execution evidence can be explicitly copied or exported', (tester) async {
    final report = suggestionReportFixture([
      suggestionAttemptFixture(PreviewSuggestionOutcome.sourceInvalidated),
    ], invalidated: true);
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
    await tester.pumpWidget(_actions(null));
    expect(find.text('Copy JSON report'), findsNothing);
    expect(find.text('Save JSON file'), findsNothing);
    await tester.pumpWidget(_actions(report));
    expect(find.textContaining('1 retained, 0 omitted'), findsOneWidget);
    expect(copied, isNull);
    expect(exported, isNull);
    await _tap(tester, 'Copy JSON report');
    await _tap(tester, 'Save JSON file');
    expect(copied, report.toJson());
    expect(exported, report.toJson());
  });
}
