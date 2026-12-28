import 'dart:ui';

import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';

import 'preview_fixture.dart';

const mappedStamp = LocalVideoStamp(
  resolvedPath: '/tmp/preview.mp4', size: 100, modifiedUs: 1, changedUs: 1,
);

const mappedTimes = [0, 8000, 12000, 16000, 24000, 32000, 40000];
const _acceptedTimes = [8000, 16000, 24000, 32000, 40000];

/// Generated fixture metadata, not a native capture or physical measurement.
SelectedVideoFrame trajectoryFrame(int time, {
  bool mapped = true, bool conflict = false, bool native = true, bool aspect = true,
  List<int>? nativeTime,
}) => SelectedVideoFrame.fromMap({
  'actualTimestampUs': time,
  if (native) 'nativeTime': nativeTime ?? [time, 1000000],
  'width': 120,
  'height': 80,
  'pngBytes': previewFixture().pngBytes,
  if (mapped) 'geometry': {
    'kind': 'androidDecodedLumaV1',
    'decodedWidth': 84,
    'decodedHeight': 126,
    'cropLeft': 3,
    'cropTop': 4,
    'cropWidth': 80,
    'cropHeight': 120,
    'sampleWidth': 80,
    'sampleHeight': 120,
    'rotationDegrees': 90,
    if (aspect) 'pixelAspect': {
      'track': {'width': 2, 'height': 1},
      'decoder': {'width': conflict ? 1 : 4, 'height': conflict ? 1 : 2},
    },
  },
});

typedef TrajectoryFrameFactory = SelectedVideoFrame Function(int time);

ManualPreviewPoint _point(
  VideoMetadata metadata, SelectedVideoFrame frame, int i, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
}) =>
    ManualPreviewPoint.create(
      metadata: metadata, frame: frame, imagePoint: Offset(20.5 + i * 20, 20.5),
      status: status,
    );

PreviewTrack _track(VideoMetadata metadata, TrajectoryFrameFactory frame) {
  var track = const PreviewTrack.empty();
  for (var i = 0; i < _acceptedTimes.length; i++) {
    track = track.upsert(_point(metadata, frame(_acceptedTimes[i]), i));
  }
  track = track.upsert(_point(metadata, frame(12000), 3, status: PreviewPointStatus.uncertain));
  return track
    .selectBoundary(track.points.first.frameIdentity, MeasurementBoundary.start)
    .selectBoundary(track.points[4].frameIdentity, MeasurementBoundary.end);
}

PreviewEvidencePlan mappedTrajectoryPlan(VideoMetadata metadata, {
  TrajectoryFrameFactory frame = trajectoryFrame,
  Offset end = const Offset(100.5, 60.5),
}) => PreviewEvidencePlan.create(
  metadata: metadata,
  calibration: PreviewCalibration.create(
    metadata: metadata, frame: frame(0), pointA: const Offset(20.5, 20.5),
    pointB: end, knownDistanceMetres: 0.8,
  ),
  track: _track(metadata, frame),
);

VideoTimestampIndex mappedIndex({
  bool calibration = true, bool mismatch = false, bool native = true,
}) {
  final times = calibration ? mappedTimes : mappedTimes.skip(1).toList();
  return VideoTimestampIndex.fromMap({
    'timestampsUs': times,
    if (native) 'nativeTimes': times.map((t) =>
      mismatch && t == 16000 ? [160001, 10000000] : [t, 1000000],
    ).toList(),
  }, duration: const Duration(seconds: 1));
}

class MappedTimestampSource implements VideoTimestampSource {
  @override
  Future<VideoTimestampIndex> load({
    required Uri videoUri, required Duration duration,
  }) async => mappedIndex();
}
