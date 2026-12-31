import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/recording/live_guide_viewport.dart';

const _outer = ValueKey('outer');
const _preview = ValueKey('preview');
const _overlay = ValueKey('overlay');

Widget _fixture(double ratio) => MaterialApp(
  home: Center(
    child: SizedBox(
      key: _outer, width: 320, height: 180,
      child: LiveGuideViewport(
        aspectRatio: ratio,
        preview: const ColoredBox(key: _preview, color: Colors.black),
        overlay: const ColoredBox(key: _overlay, color: Colors.transparent),
      ),
    ),
  ),
);

void _expectViewport(WidgetTester tester, Size size) {
  final outer = tester.getRect(find.byKey(_outer));
  final preview = tester.getRect(find.byKey(_preview));
  expect(preview, tester.getRect(find.byKey(_overlay)));
  expect(preview.size, size);
  expect(preview.center, outer.center);
}

void main() {
  testWidgets('guides fit portrait preview, not the outer landscape box', (tester) async {
    await tester.pumpWidget(_fixture(9 / 16));
    _expectViewport(tester, const Size(101.25, 180));
  });

  testWidgets('guide bounds follow changes in preview aspect ratio', (tester) async {
    await tester.pumpWidget(_fixture(16 / 9));
    _expectViewport(tester, const Size(320, 180));
    await tester.pumpWidget(_fixture(2));
    _expectViewport(tester, const Size(320, 160));
  });

  testWidgets('guide layer does not intercept preview gestures', (tester) async {
    var previewTaps = 0;
    var overlayTaps = 0;
    await tester.pumpWidget(MaterialApp(home: LiveGuideViewport(
      aspectRatio: 1,
      preview: GestureDetector(behavior: HitTestBehavior.opaque,
        onTap: () => previewTaps++),
      overlay: GestureDetector(behavior: HitTestBehavior.opaque,
        onTap: () => overlayTaps++),
    )));
    await tester.tap(find.byType(LiveGuideViewport));
    expect(previewTaps, 1);
    expect(overlayTaps, 0);
  });
}
