import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/domain/entities/preview_archive_plan.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';
import 'package:pacelens/domain/services/preview_template_tracker.dart';
import 'package:pacelens/domain/services/preview_validation_report.dart';
import 'package:pacelens/features/frame_preview/preview_tracking_proposal.dart';

import '../fixtures/preview_evidence_fixture.dart';
import '../fixtures/preview_fixture.dart';

const _evidence = PreviewReciprocalEvidence(
  forwardCorrelation: 0.93, forwardMargin: 0.12,
  reverseCorrelation: 0.91, reverseMargin: 0.11, reverseResidualPixels: 1.0,
);

// Synthetic point and scores only, never captured device evidence.
ManualPreviewPoint _point(int time, {
  Offset position = const Offset(40, 20),
  PreviewPointStatus status = PreviewPointStatus.accepted,
  Uri? uri,
  List<int>? nativeTime,
}) => ManualPreviewPoint.create(
  metadata: previewMetadata(uri: uri),
  frame: previewFixture(actualTimestampUs: time, nativeTime: nativeTime ?? [time, 1000000]),
  imagePoint: position,
  status: status,
);

PreviewTrackingProposal _proposal(PreviewTrack track, ManualPreviewPoint seed,
    ManualPreviewPoint target, {PreviewReciprocalEvidence? evidence = _evidence}) =>
    PreviewTrackingProposal(
      seed: seed, target: target.frameIdentity, point: const Offset(42.5, 20.5),
      appearanceEvidence: evidence, trackSnapshot: track,
    );

void main() {
  test('archive defaults to measurement frames and preserves order', () async {
    final evidence = (await _report(_reviewTrack())).plan;
    final archive = PreviewArchivePlan.select(evidence);
    expect(archive.frames, evidence.frames);
    expect(archive.additionalFrames, isEmpty);
    expect(() => archive.frames.clear(), throwsUnsupportedError);
  });

  test('appearance membership adds nonaccepted targets within budget', () async {
    final evidence = (await _report(_reviewTrack())).plan;
    final archive = PreviewArchivePlan.select(evidence, includeAppearance: true, limit: 3);
    expect(archive.frames.take(evidence.frames.length), evidence.frames);
    expect(archive.additionalFrames.single.timestamp.inMicroseconds, 16000);
    expect(PreviewArchivePlan.select(evidence, includeAppearance: true, limit: 2)
        .additionalFrames, isEmpty);
    expect(() => PreviewArchivePlan.select(evidence, limit: 1), throwsArgumentError);
    expect(() => PreviewArchivePlan.select(evidence, limit: 65), throwsArgumentError);
  });

  test('historical seed and target pair admitted atomically', () async {
    final evidence = (await _report(_historicalReviewTrack())).plan;
    final constrained = PreviewArchivePlan.select(evidence, includeAppearance: true, limit: 3);
    expect(constrained.additionalFrames.map((frame) => frame.timestamp.inMicroseconds), [8000]);
    final expanded = PreviewArchivePlan.select(evidence, includeAppearance: true, limit: 4);
    expect(expanded.additionalFrames.map((frame) => frame.timestamp.inMicroseconds), [8000, 16000]);
    expect(evidence.frames.length, 2);
  });
  test('reviewed proposal retains original seed, coordinates and raw scores', () {
    final seed = _point(8000);
    final draft = _point(16000, position: const Offset(45, 21));
    final track = const PreviewTrack.empty().upsert(seed);
    final reviewed = _proposal(track, seed, draft).recordReview(track, draft);
    final evidence = reviewed.appearanceReview!;
    expect(reviewed.imagePoint, draft.imagePoint);
    expect(reviewed.status, PreviewPointStatus.accepted);
    expect(evidence.proposedPoint, const Offset(42.5, 20.5));
    expect(evidence.seedFrame, seed.frameIdentity);
    expect(evidence.seedPoint, seed.imagePoint);
    expect(evidence.evidence, same(_evidence));
    expect(draft.appearanceReview, isNull);
  });

  test('enriched saved point keeps assisted continuation identity contract', () {
    final seed = _point(8000);
    final draft = _point(16000);
    final track = const PreviewTrack.empty().upsert(seed);
    final run = PreviewAssistedReviewRun.start(track);
    final proposal = _proposal(track, seed, draft);
    final reviewed = proposal.recordReview(track, draft);
    final updated = track.upsert(reviewed);
    expect(run.afterAccepted(proposal, reviewed, updated)?.remaining, 3);
    expect(run.afterAccepted(proposal, draft, updated), isNull);
  });

  test('stale track, changed frame and foreign source cannot record a review', () {
    final seed = _point(8000);
    final target = _point(16000);
    final track = const PreviewTrack.empty().upsert(seed);
    final proposal = _proposal(track, seed, target);
    final changed = track.upsert(_point(8000, position: const Offset(12, 12)));
    expect(() => proposal.recordReview(changed, target), throwsFormatException);
    expect(() => proposal.recordReview(track, _point(24000)), throwsFormatException);
    final foreign = _point(16000, uri: Uri.file('/tmp/other.mp4'));
    expect(() => proposal.recordReview(track, foreign), throwsFormatException);
  });

  test('no scores means no claimed review and invalid scores are refused', () {
    final seed = _point(8000);
    final target = _point(16000);
    final track = const PreviewTrack.empty().upsert(seed);
    final absent = _proposal(track, seed, target, evidence: null);
    expect(absent.recordReview(track, target), same(target));
    const invalid = PreviewReciprocalEvidence(
      forwardCorrelation: double.nan, forwardMargin: 0.1,
      reverseCorrelation: 0.9, reverseMargin: 0.1, reverseResidualPixels: 0,
    );
    final proposal = _proposal(track, seed, target, evidence: invalid);
    expect(() => proposal.recordReview(track, target), throwsFormatException);
  });

  test('successful match score bounds are inclusive', () {
    const boundary = PreviewReciprocalEvidence(
      forwardCorrelation: 0.85, forwardMargin: 0.08,
      reverseCorrelation: 1, reverseMargin: 2, reverseResidualPixels: 2,
    );
    expect(boundary.isSuccessfulMatch, isTrue);
  });

  test('weak finite evidence cannot be attached to an appearance review', () {
    const weak = PreviewReciprocalEvidence(
      forwardCorrelation: 0.84, forwardMargin: 0.12,
      reverseCorrelation: 0.9, reverseMargin: 0.1, reverseResidualPixels: 0,
    );
    expect(weak.isFinite, isTrue);
    expect(weak.isSuccessfulMatch, isFalse);
    final seed = _point(8000);
    final target = _point(16000);
    final track = const PreviewTrack.empty().upsert(seed);
    expect(() => _proposal(track, seed, target, evidence: weak).recordReview(track, target),
        throwsFormatException);
  });

  test('appearance review refuses an exact over-limit gap despite rounded keys', () {
    final seed = _point(8000);
    final track = const PreviewTrack.empty().upsert(seed);
    final boundary = _point(108000);
    final over = _point(108000, nativeTime: [540001, 5000000]);
    expect(_proposal(track, seed, boundary).recordReview(track, boundary).appearanceReview,
        isNotNull);
    expect(() => _proposal(track, seed, over).recordReview(track, over), throwsFormatException);
  });

  test('manual replacement removes old proposal provenance', () {
    final seed = _point(8000);
    final target = _point(16000, status: PreviewPointStatus.rejected);
    final track = const PreviewTrack.empty().upsert(seed);
    final reviewed = _proposal(track, seed, target).recordReview(track, target);
    final updated = track.upsert(reviewed);
    expect(updated.forFrame(target.frameIdentity)?.appearanceReview, isNotNull);
    final manual = _point(16000, position: const Offset(47, 21));
    final corrected = updated.upsert(manual);
    expect(corrected.forFrame(target.frameIdentity), same(manual));
    expect(corrected.forFrame(target.frameIdentity)?.appearanceReview, isNull);
  });

  test('debug export distinguishes accepted and nonaccepted target rechecks', () async {
    final track = _reviewTrack();
    final report = await _report(track);
    final json = jsonDecode(report.toJson()) as Map<String, dynamic>;
    final reviews = json['appearanceReviews'] as List<dynamic>;
    expect(reviews, hasLength(2));
    expect(reviews[0]['reviewStatus'], 'uncertain');
    expect(reviews[0]['targetIncludedInRecheck'], isFalse);
    expect(reviews[1]['reviewStatus'], 'accepted');
    expect(reviews[1]['targetIncludedInRecheck'], isTrue);
    expect(reviews[1]['seedIncludedInRecheck'], isTrue);
    expect(reviews[1]['target']['nativePts'], ['24000', 1000000]);
    expect(reviews[1]['seed']['nativePts'], ['8000', 1000000]);
    expect(reviews[1]['target']['previewSize'], json['acceptedPoints'].last['previewSize']);
    expect(reviews[1]['seed']['previewSize'], json['acceptedPoints'].first['previewSize']);
    expect(reviews[1]['target']['geometry'], json['acceptedPoints'].last['geometry']);
    expect(reviews[1]['seed']['geometry'], json['acceptedPoints'].first['geometry']);
    expect(reviews[1]['kind'], 'reciprocalPatchV1');
    expect(reviews[1]['proposedPreviewPoint'], [42.5, 20.5]);
    expect(reviews[1]['reviewedPreviewPoint'], [46.0, 21.0]);
    expect(reviews[1]['reciprocal']['forwardCorrelation'], 0.93);
    expect(report.toJson(), isNot(contains('/tmp/preview.mp4')));
  });

  test('seed outside window remains historical, not included in recheck', () async {
    final original = _reviewTrack();
    final target = original.points.last;
    final last = _point(32000);
    final track = original.upsert(last).clearWindow()
        .selectBoundary(target.frameIdentity, MeasurementBoundary.start)
        .selectBoundary(last.frameIdentity, MeasurementBoundary.end);
    final report = await _report(track);
    final json = jsonDecode(report.toJson()) as Map<String, dynamic>;
    final reviews = json['appearanceReviews'] as List<dynamic>;
    expect(reviews, hasLength(1));
    expect(reviews.single['seedIncludedInRecheck'], isFalse);
    expect(reviews.single['targetIncludedInRecheck'], isTrue);
  });
}

PreviewTrack _reviewTrack() {
  final seed = _point(8000);
  final first = _point(16000, status: PreviewPointStatus.uncertain);
  final last = _point(24000, position: const Offset(46, 21));
  var track = const PreviewTrack.empty().upsert(seed);
  track = track.upsert(_proposal(track, seed, first).recordReview(track, first));
  track = track.upsert(_proposal(track, seed, last).recordReview(track, last));
  return track.selectBoundary(seed.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(last.frameIdentity, MeasurementBoundary.end);
}

Future<PreviewValidationReport> _report(PreviewTrack track) async {
  final metadata = previewMetadata();
  final frame = previewFixture(actualTimestampUs: 24000, nativeTime: [24000, 1000000]);
  final plan = PreviewEvidencePlan.create(
    metadata: metadata, calibration: evidenceCalibration(metadata, frame), track: track,
  );
  final recheck = await const PreviewEvidenceVerifier().verify(
    plan, check: (_) async => true, shouldContinue: () => true, onProgress: (_) {},
  );
  return PreviewValidationReport(plan: plan, recheck: recheck,
    profileId: MeasurementProfileId.cricket, trajectoryStatus: null, rate: null);
}

PreviewTrack _historicalReviewTrack() {
  final seed = _point(8000);
  final start = _point(12000);
  final track = _reviewTrack().upsert(start).clearWindow();
  return track.selectBoundary(start.frameIdentity, MeasurementBoundary.start)
      .selectBoundary(track.points.last.frameIdentity, MeasurementBoundary.end)
      .remove(seed.frameIdentity);
}
