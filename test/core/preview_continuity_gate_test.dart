import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/preview_continuity_gate.dart';

import '../fixtures/preview_fixture.dart';

const _gate = PreviewContinuityGate();

// Synthetic accepted annotations and exact rational fixtures, not native observations.
ManualPreviewPoint _point(int micros, Offset position, {
  PreviewPointStatus status = PreviewPointStatus.accepted,
  bool native = true,
}) => ManualPreviewPoint.create(
  metadata: previewMetadata(),
  frame: previewFixture(actualTimestampUs: micros, nativeTime: native ? [micros, 1000000] : null),
  imagePoint: position,
  status: status,
);

VideoTimestampIndex _index(List<int> times) => VideoTimestampIndex.fromMap({
  'timestampsUs': times,
  'nativeTimes': times.map((time) => [time, 1000000]).toList(),
}, duration: const Duration(seconds: 1));

PreviewContinuityCheck _check(ManualPreviewPoint seed, Offset match, {
  ManualPreviewPoint? prior, bool sourceChecked = true,
  List<int> times = const [8000, 16000, 28000], int targetTime = 28000,
}) {
  final track = const PreviewTrack.empty().upsert(seed);
  return _gate.check(
    track: prior == null ? track : track.upsert(prior), seed: seed,
    target: previewFixture(actualTimestampUs: targetTime, nativeTime: [targetTime, 1000000]).identity,
    matchedPoint: match, index: _index(times), sourceChecked: sourceChecked,
  );
}

PreviewContinuityCheck _gapCheck(PreviewTrack track, ManualPreviewPoint seed,
    ManualPreviewPoint target, VideoTimestampIndex index) => _gate.check(
  track: track, seed: seed, target: target.frameIdentity,
  matchedPoint: target.imagePoint, index: index, sourceChecked: true,
);

void main() {
  final prior = _point(8000, const Offset(30, 20));
  final seed = _point(16000, const Offset(40, 24));

  test('uses actual unequal rational intervals for a motion consistency veto', () {
    final result = _check(seed, const Offset(55, 30), prior: prior);
    expect(result.status, PreviewContinuityStatus.consistent);
    expect(result.predicted, const Offset(55, 30));
    expect(result.residualPixels, 0);
    expect(result.allowsSuggestion, isTrue);
  });

  test('vetoes a high appearance match far from the predicted movement', () {
    final result = _check(seed, const Offset(30, 20), prior: prior);
    expect(result.status, PreviewContinuityStatus.inconsistent);
    expect(result.residualPixels!, greaterThan(result.tolerancePixels!));
    expect(result.allowsSuggestion, isFalse);
  });

  test('no preceding annotation retains explicit appearance-only assistance', () {
    final result = _check(seed, const Offset(30, 20), sourceChecked: false);
    expect(result.status, PreviewContinuityStatus.appearanceOnly);
    expect(result.predicted, isNull);
    expect(result.residualPixels, isNull);
    expect(result.allowsSuggestion, isTrue);
  });

  test('rejects known but uncertain or unchecked history instead of bridging it', () {
    final uncertain = _point(8000, const Offset(30, 20), status: PreviewPointStatus.uncertain);
    final rejected = _point(8000, const Offset(30, 20), status: PreviewPointStatus.rejected);
    final noNativeTime = _point(8000, const Offset(30, 20), native: false);
    for (final sample in [uncertain, rejected, noNativeTime]) {
      expect(_check(seed, const Offset(55, 30), prior: sample).allowsSuggestion, isFalse);
    }
    expect(_check(seed, const Offset(55, 30), prior: prior, sourceChecked: false).status,
      PreviewContinuityStatus.unavailable);
  });

  test('explicit preceding gap prevents appearance-only fallback', () {
    final gap = PreviewTrackGap(prior.videoUri, prior.frameIdentity);
    final track = const PreviewTrack.empty().upsert(seed).markGap(gap);
    final index = _index([8000, 16000, 28000]);
    final target = _point(28000, const Offset(55, 30));
    expect(_gate.hasUnresolvedPrior(track, seed, index), isTrue);
    final result = _gapCheck(track, seed, target, index);
    expect(result.status, PreviewContinuityStatus.unavailable);
    expect(result.allowsSuggestion, isFalse);
  });

  test('resolving the preceding gap restores normal reviewed continuity', () {
    final gap = PreviewTrackGap(prior.videoUri, prior.frameIdentity);
    final track = const PreviewTrack.empty().upsert(seed).markGap(gap).upsert(prior);
    final index = _index([8000, 16000, 28000]);
    final target = _point(28000, const Offset(55, 30));
    expect(_gate.hasUnresolvedPrior(track, seed, index), isFalse);
    expect(_gapCheck(track, seed, target, index).status, PreviewContinuityStatus.consistent);
  });

  test('older gap does not invalidate an independently reviewed adjacent pair', () {
    final old = _point(4000, const Offset(20, 15));
    final track = const PreviewTrack.empty().upsert(seed).upsert(prior)
        .markGap(PreviewTrackGap(old.videoUri, old.frameIdentity));
    final index = _index([4000, 8000, 16000, 28000]);
    final target = _point(28000, const Offset(55, 30));
    expect(_gate.hasUnresolvedPrior(track, seed, index), isFalse);
    expect(_gapCheck(track, seed, target, index).status, PreviewContinuityStatus.consistent);
    expect(track.gaps.length, 1);
  });

  test('continuity veto uses native gap even without preceding reviewed point', () {
    final target = previewFixture(actualTimestampUs: 116000, nativeTime: [580001, 5000000]);
    final index = VideoTimestampIndex.fromMap({
      'timestampsUs': [16000, 116000],
      'nativeTimes': [[16000, 1000000], [580001, 5000000]],
    }, duration: const Duration(seconds: 1));
    final result = _gate.check(
      track: const PreviewTrack.empty().upsert(seed), seed: seed,
      target: target.identity, matchedPoint: const Offset(50, 24),
      index: index, sourceChecked: true,
    );
    expect(result.status, PreviewContinuityStatus.unavailable);
  });

  test('rejects skipped target, excessive interval ratio and invalid coordinates', () {
    expect(_check(seed, const Offset(55, 30), prior: prior,
      times: [8000, 16000, 24000, 28000]).status, PreviewContinuityStatus.unavailable);
    expect(_check(seed, const Offset(55, 30), prior: prior,
      times: [8000, 16000, 40000], targetTime: 40000).status, PreviewContinuityStatus.unavailable);
    expect(_check(seed, const Offset(-1, 30), prior: prior).status, PreviewContinuityStatus.unavailable);
  });
}
