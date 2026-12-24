import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/services/live_speed_detector.dart';
import 'package:pacelens/features/recording/live_guide_evidence_card.dart';

LiveGuideMeasurement _measurement() {
  final detector = LiveSpeedDetector();
  LiveSpeedDetectionUpdate? update;
  for (final (x, time) in [(0.8, 0), (0.57, 20), (0.11, 50)]) {
    update = detector.observeMotion(normalizedX: x, coverage: 0.02,
      timestamp: Duration(milliseconds: time), distanceMetres: 5,
      timingSource: FrameTimestampSource.previewArrival);
  }
  return update!.measurement!;
}

void main() {
  testWidgets('shows saved distance, direction, timing and observed brackets', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: LiveGuideEvidenceCard(measurement: _measurement()),
    ))));
    expect(find.text('5.00 m'), findsOneWidget);
    expect(find.text('Right to left'), findsOneWidget);
    expect(find.text('Preview arrival (not sensor time)'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('30.00 ms'), findsOneWidget);
    expect(find.text('20.00 ms / 30.00 ms'), findsOneWidget);
    expect(find.text('2.0%'), findsOneWidget);
    expect(find.textContaining('not verified'), findsOneWidget);
  });
}
