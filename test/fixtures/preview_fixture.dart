import 'dart:convert';

import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_inspection_result.dart';

/// A generated solid-color PNG used only for tests, not a video observation.
SelectedVideoFrame previewFixture({int actualTimestampUs = 16000}) =>
    SelectedVideoFrame.fromMap({
      'actualTimestampUs': actualTimestampUs,
      'width': 120,
      'height': 80,
      'pngBytes': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAHgAAABQCAIAAABd+SbeAAAAqElEQVR4nO3QAQkAI'
        'ADAMKMYyUhGt4XCHTzA2Zh76ULj+cEngQbdCjToVqBBtwINuhVo0K1Ag24FGnQr0K'
        'BbgQbdCjToVqBBtwINuhVo0K1Ag24FGnQr0KBbgQbdCjToVqBBtwINuhVo0K1Ag24'
        'FGnQr0KBbgQbdCjToVqBBtwINuhVo0K1Ag24FGnQr0KBbgQbdCjToVqBBtwINuhVo'
        '0K1Ag24FGnSrA+CrKg7f8IlHAAAAAElFTkSuQmCC'
      ),
    });

VideoMetadata previewMetadata({Uri? uri}) => VideoMetadata(
  uri: uri ?? Uri.file('/tmp/preview.mp4'),
  width: 1920,
  height: 1080,
  nominalFps: 125,
  duration: const Duration(seconds: 1),
  hasStableTimestamps: true,
  isLikelyReencoded: false,
);

VideoInspectionResult previewInspection(VideoMetadata metadata) =>
    VideoInspectionResult(
      metadata: metadata,
      sampledFrameCount: 125,
      hasMonotonicTimestamps: true,
      hasDuplicatedTimestamps: false,
      hasIrregularFrameSpacing: false,
      averageFrameInterval: const Duration(microseconds: 8000),
      warnings: const [],
    );
