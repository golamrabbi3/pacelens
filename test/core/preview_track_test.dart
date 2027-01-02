import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(
  VideoMetadata metadata,
  SelectedVideoFrame frame, {
  Offset position = const Offset(40, 20),
  PreviewPointStatus status = PreviewPointStatus.accepted,
}) => ManualPreviewPoint.create(
  metadata: metadata,
  frame: frame,
  imagePoint: position,
  status: status,
);

PreviewCalibration _calibration(VideoMetadata metadata) => PreviewCalibration.create(
  metadata: metadata,
  frame: previewFixture(),
  pointA: const Offset(20, 40),
  pointB: const Offset(100, 40),
  knownDistanceMetres: 8,
);

SelectedVideoFrame _gapFrame() => previewFixture(actualTimestampUs: 24000, nativeTime: [24000, 1000000]);

void _gapTests() {
  test('unresolved sample blocks evidence window until accepted exact correction', () {
    final metadata = previewMetadata();
    final first = _point(metadata, previewFixture());
    final last = _point(metadata, previewFixture(actualTimestampUs: 32000));
    final frame = _gapFrame();
    final gap = PreviewTrackGap(metadata.uri, frame.identity);
    final original = const PreviewTrack.empty().upsert(first).upsert(last);
    final track = original.selectBoundary(first.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(last.frameIdentity, MeasurementBoundary.end).markGap(gap);
    expect(track.points, [first, last]);
    expect(track.hasWindowGaps, isTrue);
    expect(() => PreviewEvidencePlan.create(metadata: metadata, calibration: _calibration(metadata), track: track), throwsArgumentError);
    final uncertain = track.upsert(_point(metadata, frame, status: PreviewPointStatus.uncertain));
    expect(uncertain.hasWindowGaps, isTrue);
    final accepted = uncertain.upsert(_point(metadata, frame));
    expect(accepted.hasWindowGaps, isFalse);
    expect(accepted.gaps, isEmpty);
    expect(PreviewEvidencePlan.create(metadata: metadata, calibration: _calibration(metadata), track: accepted).frames, hasLength(3));
  });

  test('gap identity cannot be replaced by another raster/time digest or source', () {
    final metadata = previewMetadata();
    final frame = _gapFrame();
    final gap = PreviewTrackGap(metadata.uri, frame.identity);
    final track = const PreviewTrack.empty().markGap(gap);
    final wrong = _point(metadata, previewFixture(actualTimestampUs: 24000));
    expect(track.validate(wrong), PreviewTrackWriteStatus.timestampConflict);
    final other = PreviewTrackGap(Uri.file('/tmp/other.mp4'), frame.identity);
    expect(track.validateGap(other), PreviewTrackWriteStatus.staleSession);
    expect(track.clearWindow().gaps, [gap]);
    expect(() => track.gaps.clear(), throwsUnsupportedError);
  });
}

void main() {
  _gapTests();
  test('preview identity conservatively distinguishes time and image bytes', () {
    final frame = previewFixture();
    expect(frame.identity, previewFixture().identity);
    expect(frame.identity, isNot(alternatePreviewFixture().identity));
    expect(frame.identity, isNot(previewFixture(actualTimestampUs: 24000).identity));
    expect(frame.identity.pngSha256.length, 64);
    expect(_calibration(previewMetadata()).matches(previewMetadata(), alternatePreviewFixture()), isFalse);
  });

  test('frame owns immutable bytes for repeatable identity', () {
    final original = Uint8List.fromList(previewFixture().pngBytes);
    final frame = SelectedVideoFrame.fromMap({
      'actualTimestampUs': 16000,
      'width': 120,
      'height': 80,
      'pngBytes': original,
    });
    final identity = frame.identity;
    original[40] ^= 1;
    expect(frame.identity, identity);
    expect(frame.pngBytes, previewFixture().pngBytes);
    expect(() => frame.pngBytes[40] = 0, throwsUnsupportedError);
  });

  test('point correction replaces the exact frame while preserving timeline order', () {
    final metadata = previewMetadata();
    final early = _point(metadata, previewFixture());
    final late = _point(metadata, previewFixture(actualTimestampUs: 24000));
    final corrected = _point(metadata, previewFixture(), position: const Offset(50, 20), status: PreviewPointStatus.uncertain);
    final track = const PreviewTrack.empty().upsert(late).upsert(early).upsert(corrected);
    expect(track.points, [corrected, late]);
    expect(track.forFrame(early.frameIdentity)?.imagePoint, const Offset(50, 20));
    expect(track.remove(early.frameIdentity).points, [late]);
    expect(() => track.points.clear(), throwsUnsupportedError);
  });

  test('same timestamp with different image does not overwrite a point', () {
    final metadata = previewMetadata();
    final point = _point(metadata, previewFixture());
    final other = _point(metadata, alternatePreviewFixture());
    final track = const PreviewTrack.empty().upsert(point);
    expect(track.validate(other), PreviewTrackWriteStatus.timestampConflict);
    expect(track.forFrame(other.frameIdentity), isNull);
    expect(() => track.upsert(other), throwsStateError);
    expect(track.remove(other.frameIdentity).points, [point]);
  });

  test('different raster or source URI cannot mix into a track', () {
    final metadata = previewMetadata();
    final track = const PreviewTrack.empty().upsert(_point(metadata, previewFixture()));
    expect(track.validate(_point(metadata, smallPreviewFixture())), PreviewTrackWriteStatus.incompatibleRaster);
    final other = previewMetadata(uri: Uri.file('/tmp/another.mp4'));
    expect(track.validate(_point(other, previewFixture(actualTimestampUs: 24000))), PreviewTrackWriteStatus.staleSession);
  });

  test('out-of-image and nonfinite manual points fail validation', () {
    final metadata = previewMetadata();
    final frame = previewFixture();
    for (final position in [const Offset(-1, 0), const Offset(120, 40), const Offset(double.nan, 0)]) {
      expect(() => _point(metadata, frame, position: position), throwsFormatException);
    }
  });

  test('point capacity rejects additions but permits exact correction', () {
    final metadata = previewMetadata();
    var track = const PreviewTrack.empty();
    for (var i = 0; i < PreviewTrack.maxPoints; i++) {
      track = track.upsert(_point(metadata, previewFixture(actualTimestampUs: i)));
    }
    final extra = _point(metadata, previewFixture(actualTimestampUs: PreviewTrack.maxPoints));
    expect(track.validate(extra), PreviewTrackWriteStatus.capacityReached);
    final correction = _point(metadata, previewFixture(actualTimestampUs: 0), status: PreviewPointStatus.rejected);
    expect(track.upsert(correction).points.first.status, PreviewPointStatus.rejected);
  });

  group('workflow gates', () {
    late ProviderContainer container;
    late AnalysisWorkflowController controller;
    late VideoMetadata metadata;

    setUp(() {
      container = ProviderContainer();
      controller = container.read(analysisWorkflowProvider.notifier);
      metadata = previewMetadata();
      controller.loadImportedVideo(previewInspection(metadata));
    });
    tearDown(() => container.dispose());

    test('requires current import calibration and never generates a speed result', () {
      final point = _point(metadata, previewFixture());
      expect(controller.storePreviewPoint(metadata, point), PreviewTrackWriteStatus.calibrationRequired);
      expect(controller.storePreviewCalibration(metadata, _calibration(metadata)), isTrue);
      expect(controller.storePreviewPoint(metadata, point), PreviewTrackWriteStatus.saved);
      final state = container.read(analysisWorkflowProvider);
      expect(state.previewTrack.points, [point]);
      expect(state.observations, isEmpty);
      expect(state.result, isNull);
      expect(state.canSave, isFalse);
    });

    test('rejects mismatched anchor image and raster', () {
      controller.storePreviewCalibration(metadata, _calibration(metadata));
      final conflict = _point(metadata, alternatePreviewFixture());
      final smaller = _point(metadata, smallPreviewFixture());
      expect(controller.storePreviewPoint(metadata, conflict), PreviewTrackWriteStatus.timestampConflict);
      expect(controller.storePreviewPoint(metadata, smaller), PreviewTrackWriteStatus.incompatibleRaster);
      expect(container.read(analysisWorkflowProvider).previewTrack.points, isEmpty);
    });

    test('gap writes require current calibrated import and do not create observations', () {
      final gap = PreviewTrackGap(metadata.uri, _gapFrame().identity);
      expect(controller.storePreviewGap(metadata, gap), PreviewTrackWriteStatus.calibrationRequired);
      controller.storePreviewCalibration(metadata, _calibration(metadata));
      expect(controller.storePreviewGap(metadata, gap), PreviewTrackWriteStatus.saved);
      final state = container.read(analysisWorkflowProvider);
      expect(state.previewTrack.gaps, [gap]);
      expect(state.previewTrack.points, isEmpty);
      expect(state.observations, isEmpty);
      expect(state.result, isNull);
      controller.loadImportedVideo(previewInspection(previewMetadata()));
      expect(controller.storePreviewGap(metadata, gap), PreviewTrackWriteStatus.staleSession);
      expect(container.read(analysisWorkflowProvider).previewTrack.gaps, isEmpty);
    });

    test('reimport clears track and rejects stale point writes and deletes', () {
      final point = _point(metadata, previewFixture());
      controller.storePreviewCalibration(metadata, _calibration(metadata));
      controller.storePreviewPoint(metadata, point);
      controller.loadImportedVideo(previewInspection(previewMetadata()));
      expect(controller.storePreviewPoint(metadata, point), PreviewTrackWriteStatus.staleSession);
      expect(controller.deletePreviewPoint(metadata, point.frameIdentity), isFalse);
      expect(container.read(analysisWorkflowProvider).previewTrack.points, isEmpty);
    });
  });
}
