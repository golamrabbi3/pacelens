import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/features/frame_preview/timestamp_navigation_controls.dart';

Duration _us(int value) => Duration(microseconds: value);

VideoTimestampIndex _index() => VideoTimestampIndex.fromMap(
  {'timestampsUs': [0, 8000, 24000]},
  duration: const Duration(seconds: 1),
);

Widget _controls({
  VideoTimestampIndex? index,
  Duration anchor = Duration.zero,
  bool hasPreview = true,
  bool busy = false,
  String? error,
  VoidCallback? onLoad,
  ValueChanged<Duration>? onSeek,
}) => MaterialApp(
  home: Scaffold(
    body: TimestampNavigationControls(
      index: index,
      anchor: anchor,
      hasPreview: hasPreview,
      isBusy: busy,
      error: error,
      onLoad: onLoad ?? () {},
      onSeek: onSeek ?? (_) {},
    ),
  ),
);

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label)).onPressed != null;

// Declarative test registration.
void main() {
  testWidgets('explicit load and retry, no automatic scan', (tester) async {
    var loads = 0;
    await tester.pumpWidget(_controls(onLoad: () => loads++));
    expect(loads, 0);
    await tester.tap(find.text('Load sample timestamps'));
    expect(loads, 1);
    await tester.pumpWidget(_controls(error: 'Scan failed', onLoad: () => loads++));
    expect(find.text('Scan failed'), findsOneWidget);
    await tester.tap(find.text('Retry sample timestamps'));
    expect(loads, 2);
  });

  testWidgets('uses strict neighbours of actual decoded time', (tester) async {
    final times = <Duration>[];
    await tester.pumpWidget(_controls(index: _index(), anchor: _us(8000), onSeek: times.add));
    expect(find.text('Decoded time: 8.000 ms'), findsOneWidget);
    await tester.tap(find.text('Previous sample'));
    await tester.tap(find.text('Next sample'));
    expect(times, [_us(0), _us(24000)]);
  });

  testWidgets('disables boundary and busy controls', (tester) async {
    await tester.pumpWidget(_controls(index: _index()));
    expect(_enabled(tester, 'Previous sample'), isFalse);
    expect(_enabled(tester, 'Next sample'), isTrue);
    await tester.pumpWidget(_controls(index: _index(), anchor: _us(24000)));
    expect(_enabled(tester, 'Next sample'), isFalse);
    await tester.pumpWidget(_controls(index: _index(), anchor: _us(8000), busy: true));
    expect(_enabled(tester, 'Previous sample'), isFalse);
    expect(_enabled(tester, 'Next sample'), isFalse);
  });

  testWidgets('failed candidate can be retried without presenting it as decoded', (tester) async {
    final times = <Duration>[];
    await tester.pumpWidget(_controls(
      index: _index(), anchor: _us(8000), hasPreview: false, onSeek: times.add,
    ));
    expect(find.text('Requested time: 8.000 ms'), findsOneWidget);
    await tester.tap(find.text('Retry exact sample'));
    expect(times, [_us(8000)]);
  });
}
