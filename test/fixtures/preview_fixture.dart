import 'dart:convert';

import 'package:pacelens/domain/entities/local_video_stamp.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_inspection_result.dart';

/// A generated solid-color PNG used only for tests, not a video observation.
SelectedVideoFrame previewFixture({int actualTimestampUs = 16000, List<int>? nativeTime}) =>
    SelectedVideoFrame.fromMap({
      'actualTimestampUs': actualTimestampUs,
      if (nativeTime != null) 'nativeTime': nativeTime,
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

VideoMetadata previewMetadata({Uri? uri, LocalVideoStamp? localSource}) => VideoMetadata(
  uri: uri ?? Uri.file('/tmp/preview.mp4'),
  localSource: localSource,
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

SelectedVideoFrame alternatePreviewFixture({int actualTimestampUs = 16000}) =>
    SelectedVideoFrame.fromMap({
      'actualTimestampUs': actualTimestampUs,
      'width': 120,
      'height': 80,
      'pngBytes': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAHgAAABQCAIAAABd+SbeAAAAqElEQVR4nO3QAQkAI'
        'ADAMKMYwahGtoXCHTzA2dhr6kLj+cEngQbdCjToVqBBtwINuhVo0K1Ag24FGnQr0K'
        'BbgQbdCjToVqBBtwINuhVo0K1Ag24FGnQr0KBbgQbdCjToVqBBtwINuhVo0K1Ag24'
        'FGnQr0KBbgQbdCjToVqBBtwINuhVo0K1Ag24FGnQr0KBbgQbdCjToVqBBtwINuhVo'
        '0K1Ag24FGnSrA9KP0eGtoSjiAAAAAElFTkSuQmCC'
      ),
    });

SelectedVideoFrame smallPreviewFixture({int actualTimestampUs = 24000}) =>
    SelectedVideoFrame.fromMap({
      'actualTimestampUs': actualTimestampUs,
      'width': 80,
      'height': 60,
      'pngBytes': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAFAAAAA8CAIAAAB+RarbAAAAYElEQVR4nO3PAQkAI'
        'BDAQKMYyUhGN4awP1iA3dr3jGp9PwAGBgYGBgYeE3A94HrA9YDrAdcDrgdcD7gecD'
        '3gesD1gOsB1wOuB1wPuB5wPeB6wPWA6wHXA64HXA+4HnC9B6ShlQBh/qD7AAAAAEl'
        'FTkSuQmCC'
      ),
    });

/// Synthetic decoder metadata for tests, never a real native geometry claim.
SelectedVideoFrame mappedPreviewFixture({
  int actualTimestampUs = 16000,
  int cropLeft = 0,
  Map<String, Object?>? pixelAspect,
}) =>
    SelectedVideoFrame.fromMap({
      'actualTimestampUs': actualTimestampUs,
      'width': 120,
      'height': 80,
      'pngBytes': previewFixture().pngBytes,
      'geometry': {
        'kind': 'androidDecodedLumaV1',
        'decodedWidth': 124,
        'decodedHeight': 80,
        'cropLeft': cropLeft,
        'cropTop': 0,
        'cropWidth': 120,
        'cropHeight': 80,
        'sampleWidth': 120,
        'sampleHeight': 80,
        'rotationDegrees': 0,
        if (pixelAspect != null) 'pixelAspect': pixelAspect,
      },
    });
