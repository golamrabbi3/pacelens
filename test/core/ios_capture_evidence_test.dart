import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/ios_capture_evidence.dart';

import '../fixtures/ios_capture_evidence_fixture.dart';

void main() {
  test('preserves separate evidence domains and exact rational pairs', () {
    final evidence = IosCaptureEvidence.fromMap(iosCaptureEvidenceFixture());
    expect(evidence.writer.acceptedCount, 3);
    expect(evidence.delivered.count, 3);
    expect(evidence.encoded.sampleCount, 3);
    expect(evidence.delivered.firstPts, evidence.writer.firstPts);
    expect(evidence.writer.firstPts.toPayload(), [1200, 120]);
    expect(evidence.encoded.firstPts.toPayload(), [0, 1]);
    expect(evidence.encoded.lastPts.toPayload(), [3, 120]);
    expect(evidence.delivered.continuousElapsed, evidence.encoded.lastPts);
  });

  test('drop notifications do not produce a continuous span', () {
    final evidence = IosCaptureEvidence.fromMap(
      iosCaptureEvidenceFixture(dropped: true),
    );
    expect(evidence.delivered.dropNotifications, 1);
    expect(evidence.delivered.adjacentIntervals, 1);
    expect(evidence.delivered.continuousElapsed, isNull);
    expect(evidence.encoded.sampleCount, 3);
  });

  test('drop notifications with all adjacencies still require feasible extrema', () {
    final map = iosCaptureEvidenceFixture();
    final delivered = map['delivered']! as Map<String, Object?>;
    delivered['dropNotifications'] = 1;
    delivered.remove('continuousElapsed');
    final evidence = IosCaptureEvidence.fromMap(map);
    expect(evidence.delivered.adjacentIntervals, 2);
    expect(evidence.delivered.continuousElapsed, isNull);
    delivered['minimumInterval'] = [1, 240];
    delivered['maximumInterval'] = [1, 240];
    expect(() => IosCaptureEvidence.fromMap(map), throwsFormatException);
  });

  test('an unobserved adjacency can account for the remaining writer span', () {
    final map = iosCaptureEvidenceFixture(dropped: true);
    final delivered = map['delivered']! as Map<String, Object?>;
    delivered['minimumInterval'] = [1, 240];
    delivered['maximumInterval'] = [1, 240];
    final evidence = IosCaptureEvidence.fromMap(map);
    expect(evidence.delivered.adjacentIntervals, 1);
    expect(evidence.delivered.continuousElapsed, isNull);
  });

  test('retains exact offsets even on a large source timeline', () {
    final map = iosCaptureEvidenceFixture();
    for (final section in ['delivered', 'writer']) {
      final values = map[section]! as Map<String, Object?>;
      values['firstPts'] = [9000000000000000000, 120];
      values['lastPts'] = [9000000000000000003, 120];
    }
    final evidence = IosCaptureEvidence.fromMap(map);
    expect(evidence.encoded.lastPts.toPayload(), [3, 120]);
  });

  test('rejects unknown contract version or source', () {
    for (final value in [2, 1.0, '1', null]) {
      expect(() => IosCaptureEvidence.fromMap(
        iosCaptureEvidenceFixture()..['version'] = value,
      ), throwsFormatException);
    }
    expect(() => IosCaptureEvidence.fromMap(
      iosCaptureEvidenceFixture()..['source'] = 'camera2CaptureResult',
    ), throwsFormatException);
  });

  final contradictions = <(String, String, Object?)>[
    ('writer', 'acceptedCount', 2),
    ('delivered', 'validCount', 2),
    ('delivered', 'rejectedCount', 1),
    ('delivered', 'dropNotifications', 1),
    ('delivered', 'adjacentIntervals', 1),
    ('delivered', 'invalidIntervals', 1),
    ('delivered', 'continuousElapsed', null),
    ('delivered', 'continuousElapsed', [24, 1000]),
    ('delivered', 'minimumInterval', [1, 240]),
    ('delivered', 'maximumInterval', [3, 120]),
    ('delivered', 'minimumInterval', [0, 1]),
    ('writer', 'firstPts', [1, 0]),
    ('writer', 'lastPts', [1204, 120]),
    ('encoded', 'sampleCount', 4),
    ('encoded', 'firstPts', [1, 120]),
    ('encoded', 'lastPts', [25001, 1000000]),
    ('encoded', 'duration', [3, 120]),
    ('encoded', 'duration', [12, 1]),
    ('encoded', 'width', 4097),
    ('encoded', 'fileBytes', 128 * 1024 * 1024 + 1),
  ];
  for (final (section, key, value) in contradictions) {
    test('refuses contradictory $section.$key = $value', () {
      final map = iosCaptureEvidenceFixture();
      (map[section]! as Map<String, Object?>)[key] = value;
      expect(() => IosCaptureEvidence.fromMap(map), throwsFormatException);
    });
  }
}
