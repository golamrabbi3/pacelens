import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_inspection_result.dart';

void main() {
  test('analysis starts empty instead of loading a synthetic measurement', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final state = container.read(analysisWorkflowProvider);
    expect(state.metadata, isNull);
    expect(state.observations, isEmpty);
    expect(state.result, isNull);
    expect(state.canSave, isFalse);
  });

  test('debug results can never be saved as real measurements', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(analysisWorkflowProvider.notifier);
    controller.resetSynthetic();
    final state = container.read(analysisWorkflowProvider);
    expect(state.isSynthetic, isTrue);
    expect(state.result, isNotNull);
    expect(state.canSave, isFalse);
    expect(await controller.saveCurrentResult(), isFalse);
  });

  test('import replaces every synthetic observation and result', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(analysisWorkflowProvider.notifier);
    controller.resetSynthetic();
    controller.loadImportedVideo(_inspection());
    final state = container.read(analysisWorkflowProvider);
    expect(state.isSynthetic, isFalse);
    expect(state.observations, isEmpty);
    expect(state.calibration, isNull);
    expect(state.result, isNull);
    expect(state.canSave, isFalse);
  });
}

VideoInspectionResult _inspection() => VideoInspectionResult(
  metadata: VideoMetadata(
    uri: Uri.file('/tmp/real.mp4'), width: 1920, height: 1080,
    nominalFps: 120, duration: const Duration(seconds: 1),
    hasStableTimestamps: true, isLikelyReencoded: false,
  ),
  sampledFrameCount: 120, hasMonotonicTimestamps: true,
  hasDuplicatedTimestamps: false, hasIrregularFrameSpacing: false,
  averageFrameInterval: const Duration(microseconds: 8333),
  warnings: const [],
);
