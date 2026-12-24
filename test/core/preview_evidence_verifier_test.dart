import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/preview_evidence_plan.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/services/preview_evidence_verifier.dart';

import '../fixtures/preview_evidence_fixture.dart';
import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';

const _verifier = PreviewEvidenceVerifier();

void main() {
  test('calibration first, unique accepted points only inside selected window', () {
    final meta = previewMetadata();
    final plan = evidencePlan(meta);
    expect(plan.frames.map((f) => f.timestamp), [16000, 8000, 24000].map(replayTime));
    final shared = evidencePlan(meta, calibrationUs: 8000);
    expect(shared.frames.map((f) => f.timestamp), [8000, 24000].map(replayTime));
    expect(() => shared.frames.clear(), throwsUnsupportedError);
  });

  test('different image at same calibration timestamp is rejected', () {
    final meta = previewMetadata();
    final calibration = evidenceCalibration(meta, alternatePreviewFixture(actualTimestampUs: 8000));
    expect(() => PreviewEvidencePlan.create(
      metadata: meta, calibration: calibration, track: replayTrack(meta),
    ), throwsArgumentError);
  });

  test('incomplete, wrong source and incompatible geometry cannot form plan', () {
    final meta = previewMetadata();
    final normal = evidenceCalibration(meta, previewFixture());
    final mapped = evidenceCalibration(meta, mappedPreviewFixture());
    final other = previewMetadata(uri: Uri.file('/tmp/other.mp4'));
    for (final (calibration, track) in [
      (normal, const PreviewTrack.empty()),
      (normal, replayTrack(other)),
      (mapped, replayTrack(meta)),
    ]) {
      expect(() => PreviewEvidencePlan.create(
        metadata: meta, calibration: calibration, track: track,
      ), throwsArgumentError);
    }
  });

  test('no complete result on first mismatch', () async {
    final plan = evidencePlan(previewMetadata());
    final progress = <int>[];
    final result = await _verifier.verify(
      plan, check: (frame) async => frame == plan.frames.first,
      shouldContinue: () => true, onProgress: progress.add,
    );
    expect(result.status, PreviewEvidenceStatus.failed);
    expect(result.checked, 1);
    expect(result.failedFrame, plan.frames[1]);
    expect(progress, [1]);
  });

  test('snapshot invalidation during request does not count late match', () async {
    var current = true;
    final result = await _verifier.verify(
      evidencePlan(previewMetadata()),
      check: (_) async {
        current = false;
        return true;
      },
      shouldContinue: () => current, onProgress: (_) => fail('Late progress'),
    );
    expect(result.status, PreviewEvidenceStatus.interrupted);
    expect(result.checked, 0);
  });
}
