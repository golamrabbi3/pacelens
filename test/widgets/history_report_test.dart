import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/speed_analysis_result.dart';
import 'package:pacelens/domain/entities/history_page.dart';
import 'package:pacelens/domain/services/saved_result_report.dart';
import 'package:pacelens/features/history/history_screen.dart';
import 'package:pacelens/features/history/saved_result_detail_screen.dart';

import '../fixtures/saved_result_fixture.dart';

final _copyButton = find.text('Copy JSON report');

Widget _detail() => MaterialApp(
  home: SavedResultDetailScreen(report: SavedResultReport(savedResult())),
);

Future<void> _tapCopy(WidgetTester tester) async {
  await tester.scrollUntilVisible(_copyButton, 200);
  await tester.tap(_copyButton);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  testWidgets('history opens read-only detail and does not show a failed speed', (tester) async {
    final record = savedResult(confidence: AnalysisConfidence.failed);
    await tester.pumpWidget(ProviderScope(
      overrides: [historyProvider.overrideWith(
        (ref, before) => Stream.value(HistoryPage.fromLookahead([record])),
      )],
      child: const MaterialApp(home: HistoryScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No saved speed'), findsOneWidget);
    expect(find.text('129 km/h'), findsNothing);
    await tester.tap(find.text('No saved speed'));
    await tester.pumpAndSettle();
    expect(find.text('Saved result'), findsOneWidget);
    expect(find.text('Estimated release speed'), findsOneWidget);
    expect(find.text('Unavailable'), findsNWidgets(2));
    expect(find.text('Saved confidence'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
  });

  testWidgets('explicit copy exports JSON without source URI', (tester) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await tester.pumpWidget(_detail());
    await _tapCopy(tester);
    final json = jsonDecode(copied!) as Map<String, dynamic>;
    expect(json['releaseSpeedKph'], 128.5);
    expect(copied, isNot(contains('/private/user')));
    expect(find.text('JSON report copied.'), findsOneWidget);
  });

  testWidgets('clipboard failure reports failure, not success', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') throw PlatformException(code: 'denied');
      return null;
    });
    await tester.pumpWidget(_detail());
    await _tapCopy(tester);
    expect(find.text('Could not copy report. Try again.'), findsOneWidget);
    expect(find.text('JSON report copied.'), findsNothing);
  });
}
