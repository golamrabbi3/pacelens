import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/services/saved_result_report.dart';
import 'package:pacelens/features/history/saved_report_export_button.dart';

import '../fixtures/saved_result_fixture.dart';

const _channel = MethodChannel('pacelens/report_export');
final _button = find.widgetWithText(OutlinedButton, 'Save JSON file');

void _mock(Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

Widget _screen() => MaterialApp(
  home: Scaffold(body: SavedReportExportButton(report: SavedResultReport(savedResult()))),
);

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(_screen());
  await tester.tap(_button);
  await tester.pump();
}

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    _mock(null);
  });

  testWidgets('export waits for native completion and prevents duplicate taps', (tester) async {
    final completion = Completer<bool>();
    _mock((_) => completion.future);
    await _open(tester);
    final busy = find.widgetWithText(OutlinedButton, 'Saving report…');
    expect(tester.widget<OutlinedButton>(busy).onPressed, isNull);
    expect(find.text('JSON report saved.'), findsNothing);
    completion.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('JSON report saved.'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(_button).onPressed, isNotNull);
  });

  testWidgets('pending export survives lazy-list scrolling without another request',
      (tester) async {
    final completion = Completer<bool>();
    var calls = 0;
    _mock((_) {
      calls++;
      return completion.future;
    });
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(
      controller: controller,
      children: [
        SavedReportExportButton(report: SavedResultReport(savedResult())),
        for (var i = 0; i < 20; i++) const SizedBox(height: 200),
      ],
    ))));
    await tester.tap(_button);
    await tester.pump();
    controller.jumpTo(2000);
    await tester.pump();
    controller.jumpTo(0);
    await tester.pump();
    expect(find.text('Saving report…'), findsOneWidget);
    expect(calls, 1);
    completion.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('JSON report saved.'), findsOneWidget);
  });

  testWidgets('cancelled export does not report success', (tester) async {
    _mock((_) async => false);
    await _open(tester);
    await tester.pumpAndSettle();
    expect(find.text('File export cancelled.'), findsOneWidget);
    expect(find.text('JSON report saved.'), findsNothing);
  });

  testWidgets('write failure warns of partial file and enables retry', (tester) async {
    _mock((_) async => throw PlatformException(code: 'WRITE_FAILED'));
    await _open(tester);
    await tester.pumpAndSettle();
    expect(find.text('Could not save report. The file may be incomplete.'), findsOneWidget);
    expect(find.text('JSON report saved.'), findsNothing);
    expect(tester.widget<OutlinedButton>(_button).onPressed, isNotNull);
  });

  testWidgets('iOS enables the same file export flow', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    _mock((_) async => true);
    await _open(tester);
    await tester.pumpAndSettle();
    expect(find.text('JSON report saved.'), findsOneWidget);
  });

  testWidgets('desktop shows export unavailable without opening a picker', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    _mock((_) async => fail('Must not invoke picker'));
    await tester.pumpWidget(_screen());
    expect(_button, findsNothing);
    expect(find.text('File export is not available on this platform yet.'), findsOneWidget);
  });
}
