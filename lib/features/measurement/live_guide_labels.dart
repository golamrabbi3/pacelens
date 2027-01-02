import '../../domain/entities/frame_timing.dart';

String liveGuideTimingLabel(FrameTimestampSource source) => switch (source) {
  FrameTimestampSource.unknown => 'Unknown',
  FrameTimestampSource.previewArrival => 'Preview arrival (not sensor time)',
  FrameTimestampSource.sensorCapture => 'Reported sensor capture',
  FrameTimestampSource.videoPresentation => 'Video presentation',
};
