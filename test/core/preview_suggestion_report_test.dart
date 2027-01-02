import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/services/preview_report_fields.dart';
import 'package:pacelens/features/frame_preview/preview_suggestion_attempt.dart';

import '../fixtures/preview_suggestion_report_fixture.dart';

Map<String, dynamic> _json(List<PreviewSuggestionAttempt> attempts) =>
    jsonDecode(suggestionReportFixture(attempts).toJson()) as Map<String, dynamic>;

void main() {
  test('execution report keeps distinct requested and decoded rational PTS', () {
    final offered = suggestionAttemptFixture(PreviewSuggestionOutcome.proposed);
    final interrupted = suggestionAttemptFixture(PreviewSuggestionOutcome.interrupted);
    final json = _json([offered, interrupted]);
    expect(json['reportType'], 'debugPreviewSuggestionAttempts');
    expect(json['schemaVersion'], 3);
    expect(json['experimental'], isTrue);
    expect(json['physicalValidation'], isFalse);
    expect(json['profile'], 'cricket');
    final rows = json['attempts'] as List;
    expect(rows[0]['outcome'], 'proposed');
    expect(rows[0]['requestedNativePts'], ['2', 125]);
    expect(rows[0]['target']['nativePts'], ['16000', 1000000]);
    expect(rows[0]['target']['previewPngSha256'], offered.targetFrame!.pngSha256);
    expect(rows[0]['seedPreviewPoint'], [40.5, 20.5]);
    expect(rows[0]['proposedPreviewPoint'], [41.5, 20.5]);
    expect(rows[0]['reciprocal']['forwardCorrelation'], 0.95);
    expect(rows[0]['interruptionReason'], isNull);
    expect(rows[1]['outcome'], 'interrupted');
    expect(rows[1]['interruptionReason'], 'incompatible');
    expect(rows[1]['seed']['geometry']['cropLTWH'], [0, 0, 120, 80]);
    expect(rows[1]['target']['geometry']['cropLTWH'], [1, 0, 120, 80]);
    expect(rows[1]['target']['geometry']['trackPixelAspect'], isNull);
    expect(rows[1]['proposedPreviewPoint'], isNull);
    expect(rows[1]['reciprocal'], isNull);
    expect(rows[0]['continuityVetoedMatch'], isNull);
    expect(rows[1]['continuityVetoedMatch'], isNull);
    expect(rows[0]['humanDisposition'], isNull);
    expect(rows[1]['humanDisposition'], isNull);
  });

  test('failed and cancelled rows never fabricate target or proposal data', () {
    final outcomes = [PreviewSuggestionOutcome.unavailable, PreviewSuggestionOutcome.cancelled,
      PreviewSuggestionOutcome.abandoned, PreviewSuggestionOutcome.sourceInvalidated];
    final rows = _json(outcomes.map(suggestionAttemptFixture).toList())['attempts'] as List;
    for (var i = 0; i < outcomes.length; i++) {
      expect(rows[i]['outcome'], outcomes[i].name);
      expect(rows[i]['requestedTimestampUs'], 16000);
      expect(rows[i]['requestedNativePts'], ['2', 125]);
      expect(rows[i]['target'], isNull);
      expect(rows[i]['proposedPreviewPoint'], isNull);
      expect(rows[i]['reciprocal'], isNull);
      expect(rows[i]['interruptionReason'], isNull);
      expect(rows[i]['continuityVetoedMatch'], isNull);
      expect(rows[i]['humanDisposition'], isNull);
    }
  });

  test('snapshot is immutable, private and makes omissions explicit', () {
    final entry = suggestionAttemptFixture(PreviewSuggestionOutcome.unavailable);
    final attempts = List.filled(PreviewSuggestionLedger.capacity, entry);
    final report = suggestionReportFixture(attempts, omitted: 3, invalidated: true);
    attempts[0] = suggestionAttemptFixture(PreviewSuggestionOutcome.cancelled);
    final encoded = report.toJson();
    final json = jsonDecode(encoded) as Map<String, dynamic>;
    expect(encoded, isNot(contains('/tmp/')));
    expect(encoded, isNot(contains('file:')));
    expect(encoded, isNot(contains('pngBytes')));
    expect(json['sourceInvalidatedAtSnapshot'], isTrue);
    expect(json['videoMetadata']['localSourceStampPresent'], isTrue);
    expect(json['ledger'], {
      'capacity': 256, 'retainedCount': 256, 'omittedCount': 3,
      'allCompletedStartedAttemptsRetained': false,
      'humanDispositionsIncluded': true, 'continuityVetoedMatchesIncluded': true,
    });
    expect(json['attempts'][0]['outcome'], 'unavailable');
    expect(() => report.attempts.clear(), throwsUnsupportedError);
  });

  test('ledger snapshot keeps first explicit disposition immutably', () {
    final ledger = PreviewSuggestionLedger();
    final entry = suggestionAttemptFixture(PreviewSuggestionOutcome.proposed);
    final index = ledger.record(entry)!;
    final snapshot = ledger.attempts;
    const saved = PreviewSuggestionDisposition.unresolved();
    ledger.recordDisposition(index, saved);
    ledger.recordDisposition(index, PreviewSuggestionDisposition.unresolved());
    expect(snapshot.single.disposition, isNull);
    expect(ledger.attempts.single.disposition, same(saved));
    expect(_json(ledger.attempts)['attempts'][0]['humanDisposition'],
      {'kind': 'unresolved', 'status': null, 'previewPoint': null});
  });

  test('invalid or oversized ledger snapshots fail closed', () {
    final entry = suggestionAttemptFixture(PreviewSuggestionOutcome.unavailable);
    expect(() => suggestionReportFixture([]), throwsArgumentError);
    expect(() => suggestionReportFixture([entry], omitted: -1), throwsArgumentError);
    expect(() => suggestionReportFixture([entry], omitted: 1), throwsArgumentError);
    expect(() => suggestionReportFixture(List.filled(257, entry)), throwsArgumentError);
  });

  test('shared rational field does not convert a large native numerator to double', () {
    final time = NativePresentationTime.fromPayload([9007199254740993, 1000000000]);
    expect(PreviewReportFields.nativePts(time), ['9007199254740993', 1000000000]);
    expect(PreviewReportFields.nativePts(null), isNull);
  });
}
