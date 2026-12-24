import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/history_page.dart';
import 'package:pacelens/features/history/history_screen.dart';

import '../fixtures/saved_result_fixture.dart';

HistoryPage _firstPage() => HistoryPage.fromLookahead(List.generate(
  historyPageSize + 1,
  (index) => savedResult(id: 'record-$index'),
));

Widget _history({required HistoryPage olderPage}) => ProviderScope(
  overrides: [
    historyProvider.overrideWith(
      (ref, before) => Stream.value(before == null ? _firstPage() : olderPage),
    ),
  ],
  child: const MaterialApp(home: HistoryScreen()),
);

Future<void> _navigate(WidgetTester tester, String button) async {
  await tester.tap(find.text(button));
  await tester.pumpAndSettle();
}

TextButton _button(WidgetTester tester, String label) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, label));

void main() {
  testWidgets('navigate bounded pages and return to latest', (tester) async {
    final older = HistoryPage.fromLookahead([savedResult(releaseSpeedKph: 87)]);
    await tester.pumpWidget(_history(olderPage: older));
    await tester.pumpAndSettle();
    expect(_button(tester, 'Previous').onPressed, isNull);
    await _navigate(tester, 'Next');
    expect(find.text('Page 2'), findsOneWidget);
    expect(find.text('87 km/h'), findsOneWidget);
    expect(_button(tester, 'Next').onPressed, isNull);
    await _navigate(tester, 'Previous');
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('87 km/h'), findsNothing);
  });

  testWidgets('empty older page retains previous navigation', (tester) async {
    await tester.pumpWidget(_history(olderPage: HistoryPage.fromLookahead([])));
    await tester.pumpAndSettle();
    await _navigate(tester, 'Next');
    expect(find.text('No results on this page.'), findsOneWidget);
    expect(_button(tester, 'Next').onPressed, isNull);
    await _navigate(tester, 'Previous');
    expect(find.text('Page 1'), findsOneWidget);
  });
}
