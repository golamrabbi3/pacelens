import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/platform_providers.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';
import 'package:pacelens/features/frame_preview/frame_preview_screen.dart';
import 'package:pacelens/features/frame_preview/frame_seek_controls.dart';
import 'package:pacelens/features/frame_preview/preview_calibration_editor.dart';

import '../fixtures/preview_fixture.dart';

class _Source implements SelectedVideoFrameSource {
  @override
  Future<bool> isSupported() async => true;

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  }) async => previewFixture(actualTimestampUs: timestamp.inMicroseconds);
}

Future<PreviewCalibrationEditor> _awaitEditor(WidgetTester tester) async {
  final finder = find.byType(PreviewCalibrationEditor);
  for (var attempt = 0; attempt < 50; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return tester.widget<PreviewCalibrationEditor>(finder);
  }
  throw StateError('Decoded preview editor did not appear.');
}

Future<PreviewCalibrationEditor> _open(WidgetTester tester, ProviderContainer container) async {
  final metadata = previewMetadata();
  container.read(analysisWorkflowProvider.notifier).loadImportedVideo(previewInspection(metadata));
  tester.view.physicalSize = const Size(960, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: FramePreviewScreen(metadata: metadata)),
  ));
  return _awaitEditor(tester);
}

PreviewCalibration _draft(PreviewCalibrationEditor editor, double distance, {SelectedVideoFrame? frame}) =>
    PreviewCalibration.create(
      metadata: editor.metadata, frame: frame ?? editor.preview.frame,
      pointA: const Offset(10, 20), pointB: const Offset(90, 20),
      knownDistanceMetres: distance,
    );

ProviderContainer _container() {
  final container = ProviderContainer(overrides: [
    selectedVideoFrameSourceProvider.overrideWithValue(_Source()),
  ]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  testWidgets('calibration commit requires the displayed frame identity', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    expect(editor.onSave(_draft(editor, 5, frame: previewFixture(actualTimestampUs: 24000))), isFalse);
    expect(container.read(analysisWorkflowProvider).previewCalibration, isNull);
    final valid = _draft(editor, 5);
    expect(editor.onSave(valid), isTrue);
    expect(container.read(analysisWorkflowProvider).previewCalibration, same(valid));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old callback cannot overwrite replacement calibration on same frame', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    final replacement = _draft(editor, 8);
    container.read(analysisWorkflowProvider.notifier).storePreviewCalibration(editor.metadata, replacement);
    expect(editor.onSave(_draft(editor, 3)), isFalse);
    expect(container.read(analysisWorkflowProvider).previewCalibration, same(replacement));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old calibration callback cannot commit after same-frame reseek', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    tester.widget<FrameSeekControls>(find.byType(FrameSeekControls)).onSeek(Duration.zero);
    await tester.pump();
    final reopened = await _awaitEditor(tester);
    expect(reopened.preview.frame.identity, editor.preview.frame.identity);
    expect(editor.onSave(_draft(editor, 3)), isFalse);
    expect(reopened.onSave(_draft(reopened, 8)), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
