import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/measurement/measurement_profile_selector.dart';

void main() {
  testWidgets('specialized and manual selections show unavailable tracker',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: Scaffold(body: MeasurementProfileSelector())),
    ));
    expect(find.textContaining('Experimental general-motion'), findsOneWidget);
    await tester.tap(find.text('Specialized'));
    await tester.pumpAndSettle();
    expect(find.text('Cricket'), findsOneWidget);
    expect(find.text('Recommended capture: 240 FPS'), findsOneWidget);
    expect(find.textContaining('Tracker not implemented yet'), findsOneWidget);
    await tester.tap(find.text('Manual'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tracker not implemented yet'), findsOneWidget);
  });
}
