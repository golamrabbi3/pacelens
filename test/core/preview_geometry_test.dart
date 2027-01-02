import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/preview_geometry.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/preview_report_fields.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';

import '../fixtures/preview_fixture.dart';

Map<String, Object> _mapping({int rotation = 0}) => {
  'kind': 'androidDecodedLumaV1',
  'decodedWidth': 1320,
  'decodedHeight': 760,
  'cropLeft': 20,
  'cropTop': 20,
  'cropWidth': 1280,
  'cropHeight': 720,
  'sampleWidth': 640,
  'sampleHeight': 360,
  'rotationDegrees': rotation,
};

Map<String, Object> _iosMapping({int rotation = 0}) => _mapping(rotation: rotation)
  ..['kind'] = 'iosDecodedLumaV1'
  ..['decodedWidth'] = 1280
  ..['decodedHeight'] = 720
  ..['cropLeft'] = 0
  ..['cropTop'] = 0;

PreviewGeometry _geometry(int rotation) => PreviewGeometry.parse(
  _mapping(rotation: rotation),
  rotation == 90 || rotation == 270 ? const Size(360, 640) : const Size(640, 360),
)!;

SelectedVideoFrame _frame(int time, {int cropLeft = 0, bool mapped = true}) =>
    mapped
        ? mappedPreviewFixture(actualTimestampUs: time, cropLeft: cropLeft)
        : previewFixture(actualTimestampUs: time);

ManualPreviewPoint _point(VideoMetadata metadata, SelectedVideoFrame frame) =>
    ManualPreviewPoint.create(
      metadata: metadata,
      frame: frame,
      imagePoint: const Offset(40, 20),
      status: PreviewPointStatus.accepted,
    );

PreviewCalibration _calibration(VideoMetadata metadata, SelectedVideoFrame frame) =>
    PreviewCalibration.create(
      metadata: metadata,
      frame: frame,
      pointA: const Offset(20, 40),
      pointB: const Offset(100, 40),
      knownDistanceMetres: 8,
    );

// Declarative test registration.
void main() {
  test('maps cropped rotated pixels to the exact decimation sample', () {
    const origin = Offset(0, 0);
    expect(_geometry(0).sampledLumaPixel(origin), const Offset(20, 20));
    expect(_geometry(90).sampledLumaPixel(origin), const Offset(20, 738));
    expect(_geometry(180).sampledLumaPixel(origin), const Offset(1298, 738));
    expect(_geometry(270).sampledLumaPixel(origin), const Offset(1298, 20));
    expect(_geometry(90).sampledLumaPixel(const Offset(10.9, 50.7)), const Offset(120, 718));
    expect(_geometry(90).sampledLumaPixel(const Offset(360, 0)), isNull);
    expect(_geometry(90).sampledLumaPixel(const Offset(-1, 0)), isNull);
    expect(_geometry(90).sampledLumaPixel(const Offset(double.nan, 0)), isNull);
  });

  test('reported aspect applies along the original decoded axis after unrotation', () {
    final mapping = _mapping(rotation: 90)..['pixelAspect'] = {
      'track': {'width': 2, 'height': 1},
      'decoder': {'width': 4, 'height': 2},
    };
    final geometry = PreviewGeometry.parse(mapping, const Size(360, 640))!;
    expect(geometry.sampledLumaPixel(const Offset(10.9, 50.7)), const Offset(120, 718));
    expect(geometry.reportedAspectSample(const Offset(10.9, 50.7)), const Offset(240, 718));
  });

  test('non-integer downsampling maps the sampled bin, not a fabricated subpixel', () {
    final map = _mapping()
      ..['cropWidth'] = 641
      ..['cropHeight'] = 320
      ..['sampleHeight'] = 320;
    final geometry = PreviewGeometry.parse(map, const Size(640, 320))!;
    expect(geometry.sampledLumaPixel(const Offset(639.9, 319.9)), const Offset(659, 339));
  });

  test('sample step accounts for noninteger decimation and aspect before rotation', () {
    final map = _mapping(rotation: 90)
      ..['cropWidth'] = 641
      ..['cropHeight'] = 320
      ..['sampleHeight'] = 320
      ..['pixelAspect'] = {
        'track': {'width': 2, 'height': 1},
        'decoder': {'width': 4, 'height': 2},
      };
    final geometry = PreviewGeometry.parse(map, const Size(320, 640))!;
    expect(geometry.reportedAspectSampleStep, const Size(4, 1));
    expect(_geometry(0).reportedAspectSampleStep, isNull);
  });

  test('rejects contradictory or malformed geometry rather than inventing mapping', () {
    const size = Size(640, 360);
    final changes = <String, Object>{
      'kind': 'unknown',
      'decodedWidth': 0,
      'cropLeft': 41,
      'cropHeight': 0,
      'sampleWidth': 639,
      'rotationDegrees': 45,
      'decodedHeight': 760.5,
    };
    for (final change in changes.entries) {
      expect(() => PreviewGeometry.parse(_mapping()..[change.key] = change.value, size), throwsFormatException);
    }
    expect(() => PreviewGeometry.parse(_mapping(rotation: 90), size), throwsFormatException);
    expect(() => PreviewGeometry.parse('not a map', size), throwsFormatException);
  });

  test('iOS full luma mapping is distinct from Android and has unknown aspect', () {
    final mapping = _iosMapping(rotation: 90);
    const size = Size(360, 640);
    final android = PreviewGeometry.parse(mapping..['kind'] = 'androidDecodedLumaV1', size);
    final ios = PreviewGeometry.parse(mapping..['kind'] = 'iosDecodedLumaV1', size)!;
    expect(ios.sampledLumaPixel(Offset.zero), const Offset(0, 718));
    expect(ios.reportedAspectSample(Offset.zero), isNull);
    expect(ios, isNot(android));
    expect(() => PreviewGeometry.parse(mapping..['cropLeft'] = 1, size), throwsFormatException);
  });

  test('iOS aspect reports remain distinct and gate corrected sample mapping', () {
    final mapping = _iosMapping();
    const upright = Size(640, 360);
    final agreed = PreviewGeometry.parse(mapping..['pixelAspect'] = {
      'track': {'width': 2, 'height': 1},
      'decoder': {'width': 4, 'height': 2},
    }, upright)!;
    expect(agreed.reportedAspectSample(const Offset(10, 10)), const Offset(40, 20));
    final conflict = PreviewGeometry.parse(mapping..['pixelAspect'] = {
      'track': {'width': 2, 'height': 1},
      'decoder': {'width': 1, 'height': 1},
    }, upright)!;
    expect(conflict.reportedAspectSample(const Offset(10, 10)), isNull);
    expect(agreed, isNot(conflict));
  });

  test('decoder range preserves legacy, explicit unknown and known reports', () {
    const size = Size(640, 360);
    final legacy = PreviewGeometry.parse(_mapping(), size)!;
    final unknown = PreviewGeometry.parse(_mapping()..['decoderColorRange'] = 'unknown', size)!;
    final full = PreviewGeometry.parse(_mapping()..['decoderColorRange'] = 'full', size)!;
    expect(legacy.decoderColorRange, isNull);
    expect(unknown.decoderColorRange, PreviewDecoderColorRange.unknown);
    expect(full.decoderColorRange, PreviewDecoderColorRange.full);
    expect(legacy, isNot(unknown));
    expect(unknown, isNot(full));
    expect(PreviewReportFields.geometry(full)?['decoderColorRange'], 'full');
    expect(PreviewReportFields.geometry(legacy)?['decoderColorRange'], isNull);
  });

  test('invalid or impossible decoder range does not become a mapping', () {
    const size = Size(640, 360);
    expect(() => PreviewGeometry.parse(_mapping()..['decoderColorRange'] = 1, size), throwsFormatException);
    expect(() => PreviewGeometry.parse(_iosMapping()..['decoderColorRange'] = 'full', size), throwsFormatException);
    final limited = PreviewGeometry.parse(_iosMapping()..['decoderColorRange'] = 'limited', size)!;
    expect(limited.decoderColorRange, PreviewDecoderColorRange.limited);
  });

  test('renderer color is explicit and part of preview identity', () {
    const size = Size(640, 360);
    final color = {'matrix': 'bt601', 'matrixSource': 'fallback', 'range': 'limited'};
    final mapping = _mapping()..['decoderColorRange'] = 'unknown';
    final legacy = PreviewGeometry.parse(mapping, size)!;
    mapping['rendererColor'] = color;
    final rendered = PreviewGeometry.parse(mapping, size)!;
    expect(rendered, isNot(legacy));
    expect(PreviewReportFields.geometry(rendered)?['rendererColor'], color);
    color['range'] = 'full';
    expect(() => PreviewGeometry.parse(mapping, size), throwsFormatException);
  });

  test('missing mapping is unknown and matching digest cannot hide geometry change', () {
    final first = _frame(8000);
    final shifted = _frame(8000, cropLeft: 2);
    final unknown = _frame(8000, mapped: false);
    expect(unknown.geometry, isNull);
    expect(first.identity.pngSha256, shifted.identity.pngSha256);
    expect(first.identity, isNot(shifted.identity));
    expect(first.identity, _frame(8000).identity);
    expect(first.identity.hasSameRaster(unknown.identity), isFalse);
  });

  test('track rejects geometry changes even when preview dimensions are identical', () {
    final metadata = previewMetadata();
    final track = const PreviewTrack.empty().upsert(_point(metadata, _frame(8000)));
    expect(track.validate(_point(metadata, _frame(16000))), PreviewTrackWriteStatus.saved);
    expect(track.validate(_point(metadata, _frame(16000, cropLeft: 2))), PreviewTrackWriteStatus.incompatibleRaster);
    expect(track.validate(_point(metadata, _frame(16000, mapped: false))), PreviewTrackWriteStatus.incompatibleRaster);
  });

  test('workflow prevents incompatible calibration and point writes', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(analysisWorkflowProvider.notifier);
    final metadata = previewMetadata();
    controller.loadImportedVideo(previewInspection(metadata));
    expect(controller.storePreviewCalibration(metadata, _calibration(metadata, _frame(8000))), isTrue);
    expect(controller.storePreviewPoint(metadata, _point(metadata, _frame(16000, cropLeft: 2))), PreviewTrackWriteStatus.incompatibleRaster);
    expect(controller.storePreviewPoint(metadata, _point(metadata, _frame(16000))), PreviewTrackWriteStatus.saved);
    expect(controller.storePreviewCalibration(metadata, _calibration(metadata, _frame(24000, cropLeft: 2))), isFalse);
    expect(container.read(analysisWorkflowProvider).previewTrack.points.length, 1);
  });
}
