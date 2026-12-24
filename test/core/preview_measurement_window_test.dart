import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(
  VideoMetadata metadata,
  int time, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
  Offset position = const Offset(40, 20),
}) => ManualPreviewPoint.create(
  metadata: metadata,
  frame: previewFixture(actualTimestampUs: time),
  imagePoint: position,
  status: status,
);

PreviewTrack _track(VideoMetadata metadata) => const PreviewTrack.empty()
    .upsert(_point(metadata, 0))
    .upsert(_point(metadata, 8000))
    .upsert(_point(metadata, 16000, status: PreviewPointStatus.rejected))
    .upsert(_point(metadata, 32000))
    .upsert(_point(metadata, 40000));

PreviewTrack _window(PreviewTrack track) => track
    .selectBoundary(track.points[1].frameIdentity, MeasurementBoundary.start)
    .selectBoundary(track.points[3].frameIdentity, MeasurementBoundary.end);

PreviewCalibration _calibration(VideoMetadata metadata) => PreviewCalibration.create(
  metadata: metadata,
  frame: previewFixture(),
  pointA: const Offset(20, 40),
  pointB: const Offset(100, 40),
  knownDistanceMetres: 8,
);

// Declarative test registration.
void main() {
  test('window uses selected ordered native times and accepted points only', () {
    final track = _track(previewMetadata());
    final selected = _window(track);
    expect(track.window.isEmpty, isTrue);
    expect(selected.window.isComplete, isTrue);
    expect(selected.window.elapsed, const Duration(microseconds: 24000));
    expect(selected.windowAcceptedPoints, [track.points[1], track.points[3]]);
    expect(selected.points, track.points);
    final cleared = selected.clearWindow();
    expect(cleared.window.isEmpty, isTrue);
    expect(cleared.points, track.points);
  });

  test('partial windows expose no elapsed time or accepted set', () {
    final track = _track(previewMetadata());
    final selected = track.selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end);
    expect(selected.window.isComplete, isFalse);
    expect(selected.window.elapsed, isNull);
    expect(selected.windowAcceptedPoints, isEmpty);
    expect(selected.canSelectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start), isTrue);
  });

  test('rejects missing, rejected, same-time and reversed boundaries', () {
    final track = _window(_track(previewMetadata()));
    final conflict = alternatePreviewFixture(actualTimestampUs: 8000).identity;
    expect(track.canSelectBoundary(conflict, MeasurementBoundary.start), isFalse);
    expect(track.canSelectBoundary(track.points[2].frameIdentity, MeasurementBoundary.start), isFalse);
    expect(track.canSelectBoundary(track.points[1].frameIdentity, MeasurementBoundary.end), isFalse);
    expect(track.canSelectBoundary(track.points.last.frameIdentity, MeasurementBoundary.start), isFalse);
    expect(
      () => track.selectBoundary(conflict, MeasurementBoundary.end),
      throwsArgumentError,
    );
  });

  test('accepted correction retains boundaries; endpoint demotion clears them', () {
    final metadata = previewMetadata();
    final track = _window(_track(metadata));
    final corrected = track.upsert(_point(metadata, 8000, position: const Offset(50, 20)));
    expect(corrected.window, same(track.window));
    expect(corrected.windowAcceptedPoints.first.imagePoint, const Offset(50, 20));
    final demoted = corrected.upsert(_point(metadata, 8000, status: PreviewPointStatus.uncertain));
    expect(demoted.window.isEmpty, isTrue);
    expect(demoted.points.length, track.points.length);
    expect(demoted.windowAcceptedPoints, isEmpty);
  });

  test('adding an accepted interior point changes selection, not boundaries', () {
    final metadata = previewMetadata();
    final track = _window(_track(metadata));
    final extra = _point(metadata, 24000);
    final updated = track.upsert(extra);
    expect(updated.window, same(track.window));
    expect(updated.windowAcceptedPoints, [track.points[1], extra, track.points[3]]);
  });

  test('removing a boundary clears range; removing unrelated point does not', () {
    final track = _window(_track(previewMetadata()));
    final unrelated = track.remove(track.points.first.frameIdentity);
    expect(unrelated.window, same(track.window));
    final removed = unrelated.remove(track.window.end!);
    expect(removed.window.isEmpty, isTrue);
    expect(removed.points.length, unrelated.points.length - 1);
  });

  group('workflow window lifecycle', () {
    late ProviderContainer container;
    late AnalysisWorkflowController controller;
    late VideoMetadata metadata;

    setUp(() {
      container = ProviderContainer();
      controller = container.read(analysisWorkflowProvider.notifier);
      metadata = previewMetadata();
      controller.loadImportedVideo(previewInspection(metadata));
      controller.storePreviewCalibration(metadata, _calibration(metadata));
      for (final point in _track(metadata).points) {
        controller.storePreviewPoint(metadata, point);
      }
    });
    tearDown(() => container.dispose());

    test('current import can select bounds but generates no speed or observations', () {
      final track = container.read(analysisWorkflowProvider).previewTrack;
      expect(controller.selectPreviewBoundary(metadata, track.points[1].frameIdentity, MeasurementBoundary.start), isTrue);
      expect(controller.selectPreviewBoundary(metadata, track.points[3].frameIdentity, MeasurementBoundary.end), isTrue);
      final state = container.read(analysisWorkflowProvider);
      expect(state.previewTrack.window.isComplete, isTrue);
      expect(state.result, isNull);
      expect(state.observations, isEmpty);
      expect(state.canSave, isFalse);
      expect(controller.clearPreviewWindow(metadata), isTrue);
      expect(container.read(analysisWorkflowProvider).previewTrack.window.isEmpty, isTrue);
    });

    test('reimport resets boundaries and rejects stale selection or clear', () {
      final track = container.read(analysisWorkflowProvider).previewTrack;
      final frame = track.points.first.frameIdentity;
      expect(controller.selectPreviewBoundary(metadata, frame, MeasurementBoundary.start), isTrue);
      controller.loadImportedVideo(previewInspection(previewMetadata()));
      expect(container.read(analysisWorkflowProvider).previewTrack.window.isEmpty, isTrue);
      expect(controller.selectPreviewBoundary(metadata, frame, MeasurementBoundary.end), isFalse);
      expect(controller.clearPreviewWindow(metadata), isFalse);
    });
  });
}
