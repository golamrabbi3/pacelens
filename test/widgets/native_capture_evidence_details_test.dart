import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/domain/entities/ios_capture_evidence.dart';
import 'package:pacelens/domain/entities/native_capture_cadence.dart';
import 'package:pacelens/domain/entities/recorded_video.dart';
import 'package:pacelens/features/recording/native_capture_evidence_details.dart';

import '../fixtures/android_encoded_sample_fixture.dart';
import '../fixtures/native_recorded_clip_fixture.dart';
import '../fixtures/ios_capture_evidence_fixture.dart';
import '../fixtures/native_capture_cadence_fixture.dart';

RecordedVideo _clip({IosCaptureEvidence? evidence, String platform = 'ios',
    NativeCaptureCadence? cadence}) =>
    RecordedVideo(
      uri: Uri.file('/cache/test.mp4'),
      width: 16,
      height: 8,
      nominalFps: null,
      duration: const Duration(microseconds: 33333),
      platform: platform,
      cameraProfile: const CameraCaptureProfile(
        cameraId: 'rear', width: 16, height: 8,
        minimumFps: 120, maximumFps: 120, isHighSpeed: true,
        supportsStableTimestamps: false,
      ),
      motionScore: null,
      iosCaptureEvidence: evidence,
      captureCadence: cadence,
    );

Future<void> _show(WidgetTester tester, RecordedVideo clip) => tester.pumpWidget(
  MaterialApp(home: Scaffold(body: NativeCaptureEvidenceDetails(clip: clip))),
);

void main() {
  testWidgets('iOS shows distinct observed counts and drop caveat', (tester) async {
    final evidence = IosCaptureEvidence.fromMap(iosCaptureEvidenceFixture(dropped: true));
    await _show(tester, _clip(evidence: evidence));
    expect(find.text('Delivered samples: 3'), findsOneWidget);
    expect(find.text('Writer-accepted samples: 3'), findsOneWidget);
    expect(find.text('Reconciled encoded samples: 3'), findsOneWidget);
    expect(find.text('Drop notifications: 1 (not lost-frame count)'), findsOneWidget);
    expect(find.text('Continuous delivered span: unavailable'), findsOneWidget);
    expect(find.text('Not sensor cadence, decoded-frame index or physical accuracy.'), findsOneWidget);
    expect(find.textContaining('Camera result count'), findsNothing);
  });

  testWidgets('continuous span and interval extrema are exact PTS pairs', (tester) async {
    final evidence = IosCaptureEvidence.fromMap(iosCaptureEvidenceFixture());
    await _show(tester, _clip(evidence: evidence));
    expect(find.text('Delivered interval range: 1/120–2/120 s (exact PTS)'), findsOneWidget);
    expect(find.text('Continuous delivered span: 3/120 s (exact PTS)'), findsOneWidget);
  });

  testWidgets('Android shows exact interval evidence and result rate caveat', (tester) async {
    final cadence = NativeCaptureCadence.fromMap(androidCaptureCadenceFixture);
    await _show(tester, _clip(platform: 'android', cadence: cadence));
    expect(find.text('Camera result count: 3'), findsOneWidget);
    expect(find.text('Valid sensor timestamps: 3'), findsOneWidget);
    expect(find.text('Result interval range: 4166666–4166667 ns'), findsOneWidget);
    expect(find.text('Continuous result span: 8333333 ns'), findsOneWidget);
    expect(find.text('Observed result rate: 240.00 results/s'), findsOneWidget);
    expect(find.text('Capture-result metadata only; not verified sensor or encoded FPS.'), findsOneWidget);
  });

  testWidgets('Android faults withhold continuous rate instead of reporting zero', (tester) async {
    final cadence = NativeCaptureCadence.fromMap({
      ...androidCaptureCadenceFixture, 'lostBuffers': 1, 'continuousElapsedNs': null,
    });
    await _show(tester, _clip(platform: 'android', cadence: cadence));
    expect(find.text('Lost-buffer callbacks: 1 (not lost-frame count)'), findsOneWidget);
    expect(find.text('Continuous result span: unavailable'), findsOneWidget);
    expect(find.text('Observed result rate: unavailable'), findsOneWidget);
  });

  testWidgets('Android compressed inspection stays separate from result cadence', (tester) async {
    await _show(tester, nativeRecordedClip(encoded: androidEncodedSampleFixture()));
    expect(find.text('Compressed video samples: 3'), findsOneWidget);
    expect(find.text('Compressed PTS range: 0–25000 µs'), findsOneWidget);
    expect(find.text('Non-increasing extractor transitions: 1'), findsOneWidget);
    expect(find.text('Compressed PTS only; not decoded frames or sensor cadence.'), findsOneWidget);
    expect(find.text('Camera result count: unknown'), findsOneWidget);
  });

  testWidgets('missing iOS evidence is explicit; Android keeps its own field', (tester) async {
    await _show(tester, _clip());
    expect(find.text('iOS capture evidence unavailable.'), findsOneWidget);
    await _show(tester, _clip(platform: 'android'));
    expect(find.text('Camera result count: unknown'), findsOneWidget);
    expect(find.text('iOS capture evidence unavailable.'), findsNothing);
  });
}
