import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/services/live_guide_result_report.dart';
import 'package:pacelens/features/history/live_guide_result_detail_screen.dart';

import '../fixtures/live_guide_result_fixture.dart';

const _channel = MethodChannel('pacelens/report_export');
final _record = liveResult(warnings: ['Preview timing only. বাংলা']);
final _expected = LiveGuideResultReport(_record).toJson();

void _mock(MethodChannel channel, Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);
}

Widget _detail() => MaterialApp(
  home: LiveGuideResultDetailScreen(record: _record),
);

Future<void> _tapAction(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.scrollUntilVisible(button, 200);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    _mock(_channel, null);
    _mock(SystemChannels.platform, null);
  });

  testWidgets('explicit clipboard action copies exact live evidence', (tester) async {
    String? copied;
    _mock(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    _mock(_channel, (_) async => fail('Clipboard must not invoke the picker'));
    await tester.pumpWidget(_detail());
    expect(copied, isNull);
    await _tapAction(tester, 'Copy JSON report');
    expect(copied, _expected);
    expect(find.text('JSON report copied.'), findsOneWidget);
  });

  testWidgets('explicit file action sends the identical report on mobile', (tester) async {
    String? exported;
    _mock(_channel, (call) async {
      expect(call.method, 'saveJsonReport');
      exported = utf8.decode(call.arguments as Uint8List);
      return true;
    });
    await tester.pumpWidget(_detail());
    expect(exported, isNull);
    await _tapAction(tester, 'Save JSON file');
    expect(exported, _expected);
    expect(find.text('JSON report saved.'), findsOneWidget);
  });

  testWidgets('native cancellation never reports a saved live file', (tester) async {
    _mock(_channel, (_) async => false);
    await tester.pumpWidget(_detail());
    await _tapAction(tester, 'Save JSON file');
    expect(find.text('File export cancelled.'), findsOneWidget);
    expect(find.text('JSON report saved.'), findsNothing);
  });
}
