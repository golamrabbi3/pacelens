import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_pixel_aspect.dart';
import 'package:pacelens/domain/entities/preview_track.dart';

import '../fixtures/preview_fixture.dart';

Map<String, int> _ratio(int width, int height) =>
    {'width': width, 'height': height};

Map<String, Object?> _reports(Object? track, Object? decoder) =>
    {'track': track, 'decoder': decoder};

void main() {
  test('missing ratios never imply square pixels', () {
    final unknown = PreviewAspectEvidence.parse(null);
    expect(unknown.status, PreviewAspectStatus.unknown);
    expect(unknown, PreviewAspectEvidence.parse(_reports(null, null)));
    expect(unknown.agreedRatio, isNull);
    final track = PreviewAspectEvidence.parse(_reports(_ratio(1, 1), null));
    final decoder = PreviewAspectEvidence.parse(_reports(null, _ratio(1, 1)));
    expect(track.status, PreviewAspectStatus.trackOnly);
    expect(decoder.status, PreviewAspectStatus.decoderOnly);
    expect(track.agreedRatio, isNull);
    expect(decoder.agreedRatio, isNull);
  });

  test('compare equivalent rational ratios, not raw integer pairs', () {
    final evidence = PreviewAspectEvidence.parse(_reports(_ratio(4, 3), _ratio(8, 6)));
    final ratio = evidence.agreedRatio!;
    expect(evidence.status, PreviewAspectStatus.agreement);
    expect(ratio.width, 4);
    expect(ratio.height, 3);
    expect(ratio.widthOverHeight, closeTo(4 / 3, 1e-12));
    expect(evidence, PreviewAspectEvidence.parse(_reports(_ratio(8, 6), _ratio(4, 3))));
    final conflict = PreviewAspectEvidence.parse(_reports(_ratio(4, 3), _ratio(1, 1)));
    expect(conflict.status, PreviewAspectStatus.conflict);
    expect(conflict.agreedRatio, isNull);
  });

  test('reject malformed aspect payloads without a square-pixel fallback', () {
    for (final invalid in [
      '4:3',
      {'width': 1},
      _ratio(0, 1),
      _ratio(1, -1),
      _ratio(0x80000000, 1),
      {'width': 1.0, 'height': 1},
    ]) {
      expect(() => PreviewAspectEvidence.parse(_reports(invalid, null)), throwsFormatException);
    }
    expect(() => PreviewAspectEvidence.parse({'track': null}), throwsFormatException);
  });

  test('aspect-corrected sample requires both reports and exact raster bounds', () {
    final frame = mappedPreviewFixture(pixelAspect: _reports(_ratio(4, 3), _ratio(8, 6)));
    final geometry = frame.geometry!;
    expect(geometry.reportedAspectSample(const Offset(30.8, 20.2)), const Offset(40, 20));
    expect(geometry.reportedAspectSample(const Offset(120, 20)), isNull);
    final conflict = mappedPreviewFixture(pixelAspect: _reports(_ratio(4, 3), _ratio(1, 1)));
    expect(conflict.geometry!.reportedAspectSample(const Offset(30, 20)), isNull);
    expect(mappedPreviewFixture().geometry!.reportedAspectSample(const Offset(30, 20)), isNull);
  });

  test('changed reports invalidate identity even with identical PNG and dimensions', () {
    final first = mappedPreviewFixture(pixelAspect: _reports(_ratio(1, 1), _ratio(2, 2)));
    final changed = mappedPreviewFixture(pixelAspect: _reports(_ratio(1, 1), _ratio(4, 3)));
    final equivalent = mappedPreviewFixture(pixelAspect: _reports(_ratio(8, 8), _ratio(1, 1)));
    expect(first.identity, equivalent.identity);
    expect(first.identity.pngSha256, changed.identity.pngSha256);
    expect(first.identity.hasSameRaster(changed.identity), isFalse);
    expect(first.identity.hasSameRaster(mappedPreviewFixture().identity), isFalse);
  });

  test('track refuses changed aspect metadata across selected times', () {
    final metadata = previewMetadata();
    final first = mappedPreviewFixture(pixelAspect: _reports(_ratio(1, 1), null));
    final second = mappedPreviewFixture(
      actualTimestampUs: 24000, pixelAspect: _reports(_ratio(1, 1), _ratio(1, 1)),
    );
    final points = [first, second].map((frame) => ManualPreviewPoint.create(
      metadata: metadata, frame: frame, imagePoint: const Offset(40, 20),
      status: PreviewPointStatus.accepted,
    )).toList();
    final track = const PreviewTrack.empty().upsert(points.first);
    expect(track.validate(points.last), PreviewTrackWriteStatus.incompatibleRaster);
  });
}
