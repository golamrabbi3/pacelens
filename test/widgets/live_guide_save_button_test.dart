import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/live_guide_result_record.dart';
import 'package:pacelens/features/recording/live_guide_save_button.dart';

import '../fixtures/live_guide_result_fixture.dart';

Widget _screen(
  LiveGuideResultRecord record,
  Future<void> Function(LiveGuideResultRecord) save,
) => MaterialApp(
  home: Scaffold(
    body: LiveGuideSaveButton(
      key: ValueKey(record.id), record: record, onSave: save,
    ),
  ),
);

OutlinedButton _button(WidgetTester tester) => tester.widget<OutlinedButton>(
  find.byWidgetPredicate((widget) => widget is OutlinedButton),
);

void main() {
  testWidgets('only saves explicitly, blocks duplicate taps and confirms completion',
      (tester) async {
    final record = liveResult();
    final pending = Completer<void>();
    final attempts = <LiveGuideResultRecord>[];
    await tester.pumpWidget(_screen(record, (result) {
      attempts.add(result);
      return pending.future;
    }));
    expect(attempts, isEmpty);
    await tester.tap(find.text('Save live result locally'));
    await tester.pump();
    expect(attempts.single, same(record));
    expect(find.text('Saving live result...'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    pending.complete();
    await tester.pump();
    expect(find.text('Live result saved'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
  });

  testWidgets('failed write is sanitized and retries the identical snapshot',
      (tester) async {
    final record = liveResult();
    final attempts = <LiveGuideResultRecord>[];
    await tester.pumpWidget(_screen(record, (result) async {
      attempts.add(result);
      if (attempts.length == 1) throw StateError('internal path');
    }));
    await tester.tap(find.text('Save live result locally'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(find.textContaining('internal path'), findsNothing);
    await tester.tap(find.text('Retry saving live result'));
    await tester.pumpAndSettle();
    expect(attempts, orderedEquals([same(record), same(record)]));
    expect(find.text('Live result saved'), findsOneWidget);
  });

  testWidgets('ID conflict never confirms save or offers a futile retry', (tester) async {
    final record = liveResult();
    await tester.pumpWidget(_screen(record, (_) async {
      throw const LiveGuideResultConflict();
    }));
    await tester.tap(find.text('Save live result locally'));
    await tester.pumpAndSettle();
    expect(find.text('Live result saved'), findsNothing);
    expect(find.text('Retry saving live result'), findsNothing);
    expect(find.textContaining('It was not overwritten'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
  });

  testWidgets('scrolling away and back preserves the saved state', (tester) async {
    final record = liveResult();
    var writes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ListView(
        children: [
          LiveGuideSaveButton(key: ValueKey(record.id), record: record,
            onSave: (_) async {
              writes++;
            },
          ),
          for (var i = 0; i < 20; i++) const SizedBox(height: 200),
        ],
      )),
    ));
    await tester.tap(find.text('Save live result locally'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 4000));
    await tester.pumpAndSettle();
    expect(find.text('Live result saved'), findsOneWidget);
    expect(writes, 1);
  });

  testWidgets('completion of a replaced attempt cannot label the new result saved',
      (tester) async {
    final old = liveResult(id: 'old');
    final next = liveResult(id: 'next');
    final pending = Completer<void>();
    final attempts = <LiveGuideResultRecord>[];
    await tester.pumpWidget(_screen(old, (_) => pending.future));
    await tester.tap(find.text('Save live result locally'));
    await tester.pump();
    await tester.pumpWidget(_screen(next, (record) async {
      attempts.add(record);
    }));
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Save live result locally'), findsOneWidget);
    expect(attempts, isEmpty);
    await tester.tap(find.text('Save live result locally'));
    await tester.pumpAndSettle();
    expect(attempts.single, same(next));
    expect(find.text('Live result saved'), findsOneWidget);
  });
}
