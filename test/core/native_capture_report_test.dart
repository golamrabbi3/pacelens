import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/ios_capture_evidence.dart';
import 'package:pacelens/domain/entities/native_capture_cadence.dart';
import 'package:pacelens/domain/services/native_capture_report.dart';

import '../fixtures/android_encoded_sample_fixture.dart';
import '../fixtures/ios_capture_evidence_fixture.dart';
import '../fixtures/native_capture_cadence_fixture.dart';
import '../fixtures/native_recorded_clip_fixture.dart';

Map<String, dynamic> _decode(NativeCaptureReport report) =>
    jsonDecode(report.toJson()) as Map<String, dynamic>;

void main() {
  test('exports compressed sample metadata as optional separate exact integers', () {
    final clip = nativeRecordedClip(encoded: androidEncodedSampleFixture());
    final json = _decode(NativeCaptureReport(clip));
    expect(json['androidEncodedSampleInspection'], {
      'source': 'mediaExtractorCompressedSamplePtsUs', 'sampleCount': '3',
      'minimumPtsUs': '0', 'maximumPtsUs': '25000',
      'nonIncreasingTransitions': '1',
    });
    expect(json['androidCaptureResults'], isNull);
    expect(_decode(NativeCaptureReport(nativeRecordedClip()))
        .containsKey('androidEncodedSampleInspection'), isFalse);
  });

  test('rejects Android compressed evidence in iOS portable report', () {
    final clip = nativeRecordedClip(platform: 'ios',
      encoded: androidEncodedSampleFixture());
    expect(NativeCaptureReport(clip).isAvailable, isFalse);
  });

  test('exports Android exact metadata without identity, path or inferred rate', () {
    final cadence = NativeCaptureCadence.fromMap(androidCaptureCadenceFixture);
    final report = NativeCaptureReport(nativeRecordedClip(cadence: cadence));
    final payload = _decode(report);
    expect(payload['reportType'], 'debugNativeCapture');
    expect(payload['schemaVersion'], 1);
    expect(payload['physicalValidation'], isFalse);
    expect(payload['container']['durationUs'], '33333');
    expect(payload['container']['nominalFps'], isNull);
    expect(payload['androidCaptureResults']['continuousElapsedNs'], '8333333');
    expect(payload['iosCaptureEvidence'], isNull);
    expect(payload['reportedCaptureProfile']['maximumFps'], 120);
    expect(report.toJson(), isNot(contains('secret-')));
    expect(report.toJson(), isNot(contains('speedKph')));
  });

  test('faulted or absent Android evidence stays distinct and nullable', () {
    final cadence = NativeCaptureCadence.fromMap({
      ...androidCaptureCadenceFixture, 'lostBuffers': 1, 'continuousElapsedNs': null,
    });
    final report = _decode(NativeCaptureReport(nativeRecordedClip(cadence: cadence)));
    expect(report['androidCaptureResults']['lostBuffers'], '1');
    expect(report['androidCaptureResults']['continuousElapsedNs'], isNull);
    expect(_decode(NativeCaptureReport(nativeRecordedClip()))['androidCaptureResults'], isNull);
  });

  test('Android exact nanoseconds survive JSON readers with double-based numbers', () {
    final cadence = NativeCaptureCadence.fromMap({
      ...androidCaptureCadenceFixture,
      'minimumIntervalNs': 4611686018427387903,
      'maximumIntervalNs': 4611686018427387904,
      'continuousElapsedNs': 9223372036854775807,
      'continuousResultOffsetsNs': [0, 4611686018427387903, 9223372036854775807],
    });
    final report = _decode(NativeCaptureReport(nativeRecordedClip(cadence: cadence)));
    expect(report['androidCaptureResults']['continuousElapsedNs'], '9223372036854775807');
    expect(report['androidCaptureResults']['minimumIntervalNs'], '4611686018427387903');
    expect(report['androidCaptureResults']['continuousResultOffsetsNs'], [
      '0', '4611686018427387903', '9223372036854775807',
    ]);
  });

  test('iOS preserves separate domains and exact large rational values', () {
    final map = iosCaptureEvidenceFixture();
    for (final section in ['delivered', 'writer']) {
      final values = map[section]! as Map<String, Object?>;
      values['firstPts'] = [9000000000000000000, 120];
      values['lastPts'] = [9000000000000000003, 120];
    }
    final ios = IosCaptureEvidence.fromMap(map);
    final report = _decode(NativeCaptureReport(nativeRecordedClip(platform: 'ios', ios: ios)));
    expect(report['androidCaptureResults'], isNull);
    final evidence = report['iosCaptureEvidence'];
    expect(evidence['nativeContractVersion'], 1);
    expect(evidence['writer'].containsKey('acceptedPts'), isFalse);
    expect(evidence['delivered']['firstPts'], ['9000000000000000000', 120]);
    expect(evidence['writer']['lastPts'], ['9000000000000000003', 120]);
    expect(evidence['encoded']['lastPts'], ['3', 120]);
    expect(evidence['encoded']['sampleCount'], '3');
  });

  test('iOS v2 exports exact large writer PTS without inventing continuity', () {
    final map = iosCaptureEvidenceFixture(version: 2, dropped: true);
    for (final section in ['delivered', 'writer']) {
      final values = map[section]! as Map<String, Object?>;
      values['firstPts'] = [9000000000000000000, 120];
      values['lastPts'] = [9000000000000000003, 120];
    }
    (map['writer']! as Map<String, Object?>)['acceptedPts'] = [
      [9000000000000000000, 120], [9000000000000000001, 120],
      [9000000000000000003, 120],
    ];
    final ios = IosCaptureEvidence.fromMap(map);
    final report = _decode(NativeCaptureReport(nativeRecordedClip(platform: 'ios', ios: ios)));
    final evidence = report['iosCaptureEvidence'];
    expect(evidence['nativeContractVersion'], 2);
    expect(evidence['writer']['acceptedPts'], [
      ['9000000000000000000', 120], ['9000000000000000001', 120],
      ['9000000000000000003', 120],
    ]);
    expect(evidence['delivered']['continuousElapsed'], isNull);
  });

  test('iOS drop notification does not invent a continuous delivered span', () {
    final ios = IosCaptureEvidence.fromMap(iosCaptureEvidenceFixture(dropped: true));
    final report = _decode(NativeCaptureReport(nativeRecordedClip(platform: 'ios', ios: ios)));
    expect(report['iosCaptureEvidence']['delivered']['dropNotifications'], '1');
    expect(report['iosCaptureEvidence']['delivered']['continuousElapsed'], isNull);
  });

  test('refuses contradictory platform evidence and unsupported platform', () {
    final ios = IosCaptureEvidence.fromMap(iosCaptureEvidenceFixture());
    final cadence = NativeCaptureCadence.fromMap(androidCaptureCadenceFixture);
    for (final clip in [
      nativeRecordedClip(ios: ios),
      nativeRecordedClip(platform: 'ios', cadence: cadence),
      nativeRecordedClip(platform: 'unknown'),
    ]) {
      final report = NativeCaptureReport(clip);
      expect(report.isAvailable, isFalse);
      expect(report.toJson, throwsStateError);
    }
  });
}
