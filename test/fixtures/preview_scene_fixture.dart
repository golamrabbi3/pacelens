import 'dart:convert';
import 'dart:ui';

import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';

import 'preview_evidence_fixture.dart';

/// Synthetic checkerboard PNGs, not captured scene or motion observations.
SelectedVideoFrame scenePreview(int time) => SelectedVideoFrame.fromMap({
  'actualTimestampUs': time,
  'width': 120,
  'height': 80,
  'pngBytes': base64Decode(time == 24000 ? _inverted : _normal),
});

ManualPreviewPoint _point(VideoMetadata meta, int time) => ManualPreviewPoint.create(
  metadata: meta, frame: scenePreview(time),
  imagePoint: const Offset(40, 20), status: PreviewPointStatus.accepted,
);

PreviewEvidencePlan scenePlan(VideoMetadata meta) {
  final track = const PreviewTrack.empty().upsert(_point(meta, 8000)).upsert(_point(meta, 24000));
  return PreviewEvidencePlan.create(
    metadata: meta,
    calibration: evidenceCalibration(meta, scenePreview(16000)),
    track: track.selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end),
  );
}

const _normal =
    'iVBORw0KGgoAAAANSUhEUgAAAHgAAABQCAIAAABd+SbeAAAAvUlEQVR4nO3SsQ0AIRDAMAa7'
    'sRmQKf6RgpvUKbxmZu+tX3ddP3ik6/rBIyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWii'
    'WyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpV'
    'oolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa'
    '6FaJJrpVon/qASVFvw2iUAjkAAAAAElFTkSuQmCC';
const _inverted =
    'iVBORw0KGgoAAAANSUhEUgAAAHgAAABQCAIAAABd+SbeAAAAvUlEQVR4nO3SsQ0AIRDAMAa7'
    'sRmQKf6RgpvUKbz23jOjX3ddP3ik6/rBIyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWii'
    'WyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpV'
    'oolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa6FaJJrpVoolulWiiWyWa'
    '6FaJJrpVon/qASVFvw3KSq8pAAAAAElFTkSuQmCC';
