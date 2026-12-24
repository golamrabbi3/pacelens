import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/errors/analysis_error.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';

import '../fixtures/preview_fixture.dart';

PreviewCalibration _draft(VideoMetadata metadata, {Offset b = const Offset(100, 40)}) =>
    PreviewCalibration.create(
      metadata: metadata,
      frame: previewFixture(),
      pointA: const Offset(20, 40),
      pointB: b,
      knownDistanceMetres: 8,
    );

void main() {
  test('calibration uses preview pixels and actual timestamp', () {
    final metadata = previewMetadata();
    final draft = _draft(metadata);
    expect(draft.previewSize, const Size(120, 80));
    expect(draft.timestamp, const Duration(microseconds: 16000));
    expect(draft.calibration.metresPerPixel, closeTo(0.1, 0.00001));
    expect(draft.matches(metadata, previewFixture()), isTrue);
    expect(draft.matches(metadata, previewFixture(actualTimestampUs: 24000)), isFalse);
  });

  test('rejects coincident or out-of-preview points', () {
    final metadata = previewMetadata();
    expect(() => _draft(metadata, b: const Offset(20, 40)), throwsA(isA<InvalidCalibration>()));
    expect(() => _draft(metadata, b: const Offset(130, 40)), throwsA(isA<InvalidCalibration>()));
  });

  test('preview calibration is isolated from estimation and history', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(analysisWorkflowProvider.notifier);
    final metadata = previewMetadata();
    controller.loadImportedVideo(previewInspection(metadata));
    final draft = _draft(metadata);
    expect(controller.storePreviewCalibration(metadata, draft), isTrue);
    final state = container.read(analysisWorkflowProvider);
    expect(state.previewCalibration, same(draft));
    expect(state.calibration, isNull);
    expect(state.result, isNull);
    expect(state.canSave, isFalse);
  });

  test('reimport clears calibration and rejects stale session writes', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(analysisWorkflowProvider.notifier);
    final metadata = previewMetadata();
    controller.loadImportedVideo(previewInspection(metadata));
    final draft = _draft(metadata);
    expect(controller.storePreviewCalibration(metadata, draft), isTrue);
    controller.loadImportedVideo(previewInspection(previewMetadata()));
    expect(controller.storePreviewCalibration(metadata, draft), isFalse);
    expect(container.read(analysisWorkflowProvider).previewCalibration, isNull);
  });
}
