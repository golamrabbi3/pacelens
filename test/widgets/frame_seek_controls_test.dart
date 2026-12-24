import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/frame_preview/frame_seek_controls.dart';

void main() {
  test('millisecond input becomes a microsecond seek target, not frame index', () {
    const duration = Duration(seconds: 1);
    expect(parsePreviewTime('8.001', duration), const Duration(microseconds: 8001));
    for (final invalid in ['NaN', 'Infinity', '-1', '1000', '']) {
      expect(parsePreviewTime(invalid, duration), isNull);
    }
  });

  testWidgets('typing a target does not seek until confirmed', (tester) async {
    final targets = <Duration>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FrameSeekControls(
      duration: const Duration(seconds: 1), isBusy: false, onSeek: targets.add,
    ))));
    await tester.enterText(find.byType(TextField), '8.001');
    await tester.pump();
    expect(targets, isEmpty);
    await tester.tap(find.text('Load selected time'));
    expect(targets, [const Duration(microseconds: 8001)]);
  });

  testWidgets('review requests synchronize the precise seek field', (tester) async {
    Widget controls(Duration requested) => MaterialApp(
      home: Scaffold(body: FrameSeekControls(
        duration: const Duration(seconds: 1),
        isBusy: false,
        requestedTime: requested,
        onSeek: (_) {},
      )),
    );
    await tester.pumpWidget(controls(Duration.zero));
    await tester.pumpWidget(controls(const Duration(microseconds: 16001)));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, '16.001');
  });


  testWidgets('new exact seek resets uncommitted text even at same requested time', (tester) async {
    Widget controls(int revision) => MaterialApp(
      home: Scaffold(body: FrameSeekControls(
        duration: const Duration(seconds: 1), isBusy: false,
        requestedTime: const Duration(microseconds: 8000),
        seekRevision: revision, onSeek: (_) {},
      )),
    );
    await tester.pumpWidget(controls(1));
    await tester.enterText(find.byType(TextField), '24.000');
    await tester.pumpWidget(controls(2));
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '8.000');
  });
}
