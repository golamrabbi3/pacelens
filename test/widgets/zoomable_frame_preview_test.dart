import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/math/frame_viewport_transform.dart';
import 'package:pacelens/features/frame_preview/decoded_frame_preview.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';
import 'package:pacelens/features/frame_preview/zoomable_frame_preview.dart';

import '../fixtures/preview_fixture.dart';

final _surface = find.byType(FramePreviewViewport);

Widget _view(DecodedFramePreview preview, ValueChanged<Offset>? onPoint) =>
    MaterialApp(home: Scaffold(body: Center(child: SizedBox(
      width: 400,
      child: ZoomableFramePreview(preview: preview, onPoint: onPoint),
    ))));

FramePreviewViewport _viewport(WidgetTester tester) =>
    tester.widget<FramePreviewViewport>(_surface);

Future<void> _zoomIn(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Zoom in'));
  await tester.pump();
}

Future<DecodedFramePreview> _decode(
  WidgetTester tester, {int time = 16000},
) async {
  final preview = (await tester.runAsync(
    () => DecodedFramePreview.decode(previewFixture(actualTimestampUs: time)),
  ))!;
  addTearDown(preview.dispose);
  return preview;
}

Future<void> _tapImagePoint(WidgetTester tester, Offset point) async {
  final bounds = tester.getRect(_surface);
  final viewport = _viewport(tester);
  final transform = FrameViewportTransform(
    imageSize: const Size(120, 80),
    viewportSize: bounds.size,
    zoom: viewport.zoom,
    pan: viewport.pan,
  );
  await tester.tapAt(bounds.topLeft + transform.toViewport(point));
  await tester.pump();
}

void _expectPoint(Offset actual, Offset expected) {
  expect(actual.dx, closeTo(expected.dx, 0.00001));
  expect(actual.dy, closeTo(expected.dy, 0.00001));
}

Future<void> _panRight(WidgetTester tester) async {
  await tester.drag(_surface, const Offset(120, 0));
  await tester.pump();
}

void main() {
  testWidgets('zoom and drag preserve image coordinates without creating points', (tester) async {
    final preview = await _decode(tester);
    final points = <Offset>[];
    await tester.pumpWidget(_view(preview, points.add));
    await _zoomIn(tester);
    await _zoomIn(tester);
    expect(_viewport(tester).zoom, 4);
    await _panRight(tester);
    expect(_viewport(tester).pan.dx, greaterThan(0));
    expect(points, isEmpty);
    await _tapImagePoint(tester, const Offset(60, 40));
    _expectPoint(points.single, const Offset(60, 40));
    await tester.tap(find.text('Fit frame'));
    await tester.pump();
    expect(_viewport(tester).pan, Offset.zero);
    expect(_viewport(tester).zoom, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('new frame resets view; read-only zoom cannot add a point', (tester) async {
    final first = await _decode(tester);
    final second = await _decode(tester, time: 24000);
    await tester.pumpWidget(_view(first, null));
    await _zoomIn(tester);
    await _panRight(tester);
    expect(_viewport(tester).zoom, 2);
    expect(_viewport(tester).onPoint, isNull);
    await tester.pumpWidget(_view(second, null));
    expect(_viewport(tester).zoom, 1);
    expect(_viewport(tester).pan, Offset.zero);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
