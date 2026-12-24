import 'dart:ui';

import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';

import 'preview_fixture.dart';
import 'preview_replay_fixture.dart';

PreviewCalibration evidenceCalibration(
  VideoMetadata metadata, SelectedVideoFrame frame,
) => PreviewCalibration.create(
  metadata: metadata,
  frame: frame,
  pointA: const Offset(20, 40),
  pointB: const Offset(100, 40),
  knownDistanceMetres: 8,
);

PreviewEvidencePlan evidencePlan(VideoMetadata metadata, {int calibrationUs = 16000}) =>
    PreviewEvidencePlan.create(
      metadata: metadata,
      calibration: evidenceCalibration(
        metadata, previewFixture(actualTimestampUs: calibrationUs),
      ),
      track: replayTrack(metadata),
    );

Future<SelectedVideoFrame> exactEvidenceFrame(Duration time) async =>
    previewFixture(actualTimestampUs: time.inMicroseconds);
