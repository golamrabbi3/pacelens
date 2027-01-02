import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_frame_identity.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';

import '../fixtures/preview_fixture.dart';

// Synthetic timestamp collision, never native device evidence.
SelectedVideoFrame _oldFrame() =>
    previewFixture(actualTimestampUs: 24000, nativeTime: [240001, 10000000]);

SelectedVideoFrame _exactFrame() =>
    previewFixture(actualTimestampUs: 24000, nativeTime: [24, 1000]);

VideoTimestampIndex _index({bool rational = true}) => VideoTimestampIndex.fromMap({
  'timestampsUs': [16000, 24000, 32000],
  if (rational) 'nativeTimes': [[16, 1000], [24, 1000], [32, 1000]],
}, duration: previewMetadata().duration);

ManualPreviewPoint _point(VideoMetadata metadata, SelectedVideoFrame frame, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
}) => ManualPreviewPoint.create(metadata: metadata, frame: frame,
  imagePoint: const Offset(40, 20), status: status);

PreviewTrack _window(VideoMetadata metadata, PreviewTrackGap gap) {
  final first = _point(metadata, previewFixture());
  final last = _point(metadata, previewFixture(actualTimestampUs: 32000));
  return const PreviewTrack.empty().upsert(first).upsert(last).markGap(gap)
      .selectBoundary(first.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(last.frameIdentity, MeasurementBoundary.end);
}

PreviewCalibration _calibration(VideoMetadata metadata, SelectedVideoFrame frame) =>
    PreviewCalibration.create(metadata: metadata, frame: frame,
      pointA: const Offset(20, 40), pointB: const Offset(100, 40), knownDistanceMetres: 8);

void main() {
  final metadata = previewMetadata();
  final gap = PreviewTrackGap(metadata.uri, _oldFrame().identity);
  final exact = _exactFrame();
  final index = _index();

  test('rebind preserves unresolved state, points and window until explicit acceptance', () {
    final track = _window(metadata, gap);
    expect(track.validate(_point(metadata, exact)), PreviewTrackWriteStatus.timestampConflict);
    final rebound = track.rebindGap(gap, exact.identity, index);
    expect(rebound.gapForFrame(exact.identity)?.videoUri, metadata.uri);
    expect(rebound.points, track.points);
    expect(rebound.window, same(track.window));
    expect(rebound.hasWindowGaps, isTrue);
    expect(track.gaps, [gap]);
    expect(rebound.gapForFrame(gap.frameIdentity), isNull);
    expect(rebound.upsert(_point(metadata, exact)).hasWindowGaps, isFalse);
  });

  test('rejects stale marker, missing native index and wrong exact time', () {
    final track = const PreviewTrack.empty().markGap(gap);
    final stale = PreviewTrackGap(metadata.uri, gap.frameIdentity);
    expect(track.canRebindGap(stale, exact.identity, index), isFalse);
    expect(track.canRebindGap(gap, exact.identity, _index(rational: false)), isFalse);
    expect(track.canRebindGap(gap, gap.frameIdentity, index), isFalse);
    expect(() => track.rebindGap(stale, exact.identity, index), throwsStateError);
    final rebound = track.rebindGap(gap, exact.identity, index);
    expect(rebound.canRebindGap(rebound.gaps.single, exact.identity, index), isFalse);
  });

  test('existing uncertain point and incompatible raster block recovery', () {
    final track = const PreviewTrack.empty().markGap(gap);
    final uncertain = track.upsert(_point(metadata, _oldFrame(), status: PreviewPointStatus.uncertain));
    expect(uncertain.canRebindGap(gap, exact.identity, index), isFalse);
    final incompatible = PreviewFrameIdentity(timestamp: exact.timestamp,
      width: 119, height: exact.height, pngSha256: exact.identity.pngSha256,
      nativeTime: exact.identity.nativeTime);
    expect(track.canRebindGap(gap, incompatible, index), isFalse);
    expect(uncertain.points.single.status, PreviewPointStatus.uncertain);
  });

  _workflowTests(metadata, gap, exact, index);
}

void _workflowTests(VideoMetadata metadata, PreviewTrackGap gap, SelectedVideoFrame exact,
    VideoTimestampIndex index) {
  group('gap rebind workflow', () {
    late ProviderContainer container;
    late AnalysisWorkflowController controller;

    setUp(() {
      container = ProviderContainer();
      controller = container.read(analysisWorkflowProvider.notifier);
      controller.loadImportedVideo(previewInspection(metadata));
    });
    tearDown(() => container.dispose());

    test('rebind only current calibrated import and never creates point or result', () {
      expect(controller.rebindPreviewGap(metadata, gap, exact.identity, index), isFalse);
      expect(controller.storePreviewCalibration(metadata, _calibration(metadata, previewFixture())), isTrue);
      expect(controller.storePreviewGap(metadata, gap), PreviewTrackWriteStatus.saved);
      expect(controller.rebindPreviewGap(metadata, gap, exact.identity, index), isTrue);
      final state = container.read(analysisWorkflowProvider);
      expect(state.previewTrack.gapForFrame(exact.identity), isNotNull);
      expect(state.previewTrack.points, isEmpty);
      expect(state.observations, isEmpty);
      expect(state.result, isNull);
      controller.loadImportedVideo(previewInspection(previewMetadata()));
      expect(controller.rebindPreviewGap(metadata, gap, exact.identity, index), isFalse);
    });

    test('calibration at conflicting timestamp cannot be silently rebound', () {
      expect(controller.storePreviewCalibration(metadata, _calibration(metadata, _oldFrame())), isTrue);
      expect(controller.storePreviewGap(metadata, gap), PreviewTrackWriteStatus.saved);
      expect(controller.rebindPreviewGap(metadata, gap, exact.identity, index), isFalse);
      final state = container.read(analysisWorkflowProvider);
      expect(state.previewTrack.gaps, [gap]);
      expect(state.previewCalibration?.frameIdentity, gap.frameIdentity);
    });
  });
}
