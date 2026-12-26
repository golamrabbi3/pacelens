import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/domain/entities/ios_capture_evidence.dart';
import 'package:pacelens/domain/entities/recorded_video.dart';
import 'package:pacelens/features/recording/native_capture_evidence_details.dart';

import '../fixtures/ios_capture_evidence_fixture.dart';

RecordedVideo _clip({IosCaptureEvidence? evidence, String platform = 'ios'}) =>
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

  testWidgets('missing iOS evidence is explicit; Android keeps its own field', (tester) async {
    await _show(tester, _clip());
    expect(find.text('iOS capture evidence unavailable.'), findsOneWidget);
    await _show(tester, _clip(platform: 'android'));
    expect(find.text('Camera result count: unknown'), findsOneWidget);
    expect(find.text('iOS capture evidence unavailable.'), findsNothing);
  });
}
