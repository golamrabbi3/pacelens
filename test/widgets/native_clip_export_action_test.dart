import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/recording/native_clip_export_action.dart';

Widget _action({required bool enabled, required bool busy, required VoidCallback onExport}) =>
    MaterialApp(home: Scaffold(body: NativeClipExportAction(
      enabled: enabled, busy: busy, onExport: onExport,
    )));

void main() {
  testWidgets('MP4 export requires explicit enabled tap and is disabled while busy', (tester) async {
    var requests = 0;
    void export() {
      requests++;
    }
    final button = find.byWidgetPredicate((widget) => widget is OutlinedButton);
    await tester.pumpWidget(_action(enabled: false, busy: false, onExport: export));
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    expect(requests, 0);
    await tester.pumpWidget(_action(enabled: true, busy: false, onExport: export));
    expect(find.textContaining('provider may sync'), findsOneWidget);
    expect(requests, 0);
    await tester.tap(find.text('Save MP4 copy'));
    expect(requests, 1);
    await tester.pumpWidget(_action(enabled: true, busy: true, onExport: export));
    expect(find.text('Saving MP4…'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    expect(requests, 1);
  });
}
