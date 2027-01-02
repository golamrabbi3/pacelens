import 'dart:ui';

import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';

import 'preview_fixture.dart';

Duration replayTime(int microseconds) => Duration(microseconds: microseconds);

ManualPreviewPoint _point(
  VideoMetadata metadata,
  int timestamp, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
}) => ManualPreviewPoint.create(
  metadata: metadata,
  frame: previewFixture(actualTimestampUs: timestamp),
  imagePoint: const Offset(40, 20),
  status: status,
);

PreviewTrack replayTrack(VideoMetadata metadata, {
  PreviewPointStatus middleStatus = PreviewPointStatus.uncertain,
}) {
  final track = const PreviewTrack.empty()
      .upsert(_point(metadata, 0))
      .upsert(_point(metadata, 8000))
      .upsert(_point(metadata, 16000, status: middleStatus))
      .upsert(_point(metadata, 24000))
      .upsert(_point(metadata, 32000));
  return track
      .selectBoundary(track.points[1].frameIdentity, MeasurementBoundary.start)
      .selectBoundary(track.points[3].frameIdentity, MeasurementBoundary.end);
}

class ReplayTestSource implements SelectedVideoFrameSource {
  ReplayTestSource(this.load);

  final Future<SelectedVideoFrame> Function(Duration) load;
  final requests = <Duration>[];

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  }) {
    requests.add(timestamp);
    return load(timestamp);
  }
}
