import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_proposal.dart';

import '../fixtures/preview_fixture.dart';

ManualPreviewPoint _point(int time, {PreviewPointStatus status = PreviewPointStatus.accepted}) =>
    ManualPreviewPoint.create(
      metadata: previewMetadata(),
      frame: previewFixture(actualTimestampUs: time, nativeTime: [time, 1000000]),
      imagePoint: const Offset(40, 20), status: status,
    );

PreviewTrackingProposal _proposal(PreviewTrack track, ManualPreviewPoint seed, ManualPreviewPoint target) =>
    PreviewTrackingProposal(seed: seed, target: target.frameIdentity,
      point: const Offset(41, 20), trackSnapshot: track);

void main() {
  test('continuation requires each newly accepted exact proposal and stops at four', () {
    var seed = _point(8000);
    var track = const PreviewTrack.empty().upsert(seed);
    PreviewAssistedReviewRun? run = PreviewAssistedReviewRun.start(track);
    for (var i = 1; i <= PreviewAssistedReviewRun.maxSamples; i++) {
      final point = _point(8000 + i * 8000);
      final proposal = _proposal(track, seed, point);
      final updated = track.upsert(point);
      final current = run!;
      expect(current.sampleNumber, i);
      run = current.afterAccepted(proposal, point, updated);
      seed = point;
      track = updated;
    }
    expect(run, isNull);
    expect(track.points.length, 5);
  });

  test('target gap invalidates even a proposal without a track snapshot', () {
    final seed = _point(8000);
    final target = _point(16000);
    final track = const PreviewTrack.empty().upsert(seed);
    final proposal = PreviewTrackingProposal(
      seed: seed, target: target.frameIdentity, point: target.imagePoint,
    );
    expect(proposal.isCurrent(track, target.frameIdentity), isTrue);
    final updated = track.markGap(PreviewTrackGap(target.videoUri, target.frameIdentity));
    expect(proposal.isCurrent(updated, target.frameIdentity), isFalse);
  });

  test('uncertain, rejected, unsaved and stale proposal cannot advance', () {
    final seed = _point(8000);
    final track = const PreviewTrack.empty().upsert(seed);
    final run = PreviewAssistedReviewRun.start(track);
    final uncertain = _point(16000, status: PreviewPointStatus.uncertain);
    final rejected = _point(16000, status: PreviewPointStatus.rejected);
    final accepted = _point(16000);
    final proposal = _proposal(track, seed, accepted);
    expect(run.afterAccepted(proposal, uncertain, track.upsert(uncertain)), isNull);
    expect(run.afterAccepted(proposal, rejected, track.upsert(rejected)), isNull);
    expect(run.afterAccepted(proposal, accepted, track), isNull);
    final stale = _proposal(track.remove(seed.frameIdentity), seed, accepted);
    expect(run.afterAccepted(stale, accepted, track.upsert(accepted)), isNull);
  });
}
