import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/history_page.dart';
import 'package:pacelens/domain/entities/live_guide_result_record.dart';
import 'package:pacelens/features/history/history_screen.dart';
import 'package:pacelens/features/history/live_guide_history_screen.dart';

import '../fixtures/live_guide_result_fixture.dart';
import '../fixtures/saved_result_fixture.dart';

LiveGuideResultPage _firstPage() => LiveGuideResultPage.fromLookahead(
  List.generate(historyPageSize + 1, (index) => liveResult(id: 'live-$index')),
);

typedef _LoadPage = Future<LiveGuideResultPage> Function(HistoryCursor?);

Widget _history(_LoadPage load) => ProviderScope(
  overrides: [
    historyProvider.overrideWith(
      (ref, before) => Stream.value(HistoryPage.fromLookahead([savedResult()])),
    ),
    liveGuideHistoryProvider.overrideWith((ref, before) => load(before)),
  ],
  child: const MaterialApp(home: HistoryScreen()),
);

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

String _speedLabel(LiveGuideResultRecord record) =>
    '${record.measurement.speedKph.toStringAsFixed(1)} km/h (experimental)';

void main() {
  testWidgets('opens separate live pages, uses cursor and views saved evidence',
      (tester) async {
    final first = _firstPage();
    final older = liveResult(id: 'older', warnings: ['Original saved warning.']);
    final cursors = <HistoryCursor?>[];
    await tester.pumpWidget(_history((before) async {
      cursors.add(before);
      return before == null ? first : LiveGuideResultPage.fromLookahead([older]);
    }));
    await tester.pumpAndSettle();
    expect(cursors, isEmpty);
    await _tap(tester, 'Live results');
    expect(find.text('Page 1'), findsOneWidget);
    expect(cursors, [null]);
    await _tap(tester, 'Next');
    expect(cursors.last, first.nextCursor);
    expect(find.text('Page 2'), findsOneWidget);
    await _tap(tester, _speedLabel(older));
    expect(find.text('Saved live result'), findsOneWidget);
    expect(find.text('Experimental crossing speed'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Timing basis'), 150);
    expect(find.text('Preview arrival (not sensor time)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Original saved warning.'), 200);
    expect(find.text('Original saved warning.'), findsOneWidget);
    expect(find.text('Saved confidence'), findsNothing);
    expect(find.text('Nominal source FPS'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Page 2'), findsOneWidget);
    await _tap(tester, 'Previous');
    expect(find.text('Page 1'), findsOneWidget);
  });

  testWidgets('empty older page preserves previous navigation', (tester) async {
    await tester.pumpWidget(_history((before) async => before == null
      ? _firstPage() : LiveGuideResultPage.fromLookahead([])));
    await tester.pumpAndSettle();
    await _tap(tester, 'Live results');
    await _tap(tester, 'Next');
    expect(find.text('No results on this page.'), findsOneWidget);
    expect(tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Next')).onPressed, isNull);
    await _tap(tester, 'Previous');
    expect(find.text('Page 1'), findsOneWidget);
  });

  testWidgets('sanitizes load failure and allows explicit retry and refresh',
      (tester) async {
    var loads = 0;
    final record = liveResult();
    await tester.pumpWidget(_history((before) async {
      loads++;
      if (loads == 1) throw StateError('private database path');
      return LiveGuideResultPage.fromLookahead(loads == 2 ? [] : [record]);
    }));
    await tester.pumpAndSettle();
    await _tap(tester, 'Live results');
    expect(find.text('Could not load history. Retry'), findsOneWidget);
    expect(find.textContaining('private database path'), findsNothing);
    await _tap(tester, 'Could not load history. Retry');
    expect(find.text('No results on this page.'), findsOneWidget);
    await _tap(tester, 'Refresh page');
    expect(find.text(_speedLabel(record)), findsOneWidget);
    expect(loads, 3);
  });
}
