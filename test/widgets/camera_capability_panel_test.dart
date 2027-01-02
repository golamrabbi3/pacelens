import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/features/camera_setup/camera_setup_screen.dart';

const _candidate = CameraCaptureProfile(
  cameraId: 'rear',
  width: 1920,
  height: 1080,
  minimumFps: 30,
  maximumFps: 120,
  isHighSpeed: true,
  supportsStableTimestamps: false,
  timestampClock: CameraTimestampClock.androidRealtime,
);

void main() {
  testWidgets('advertised ranges do not imply verified recording or cadence', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [cameraProfilesProvider.overrideWith((ref) async => [_candidate])],
      child: const MaterialApp(home: CameraSetupScreen()),
    ));
    await tester.pumpAndSettle();
    final summary = find.text('1 advertised capture candidate');
    await tester.scrollUntilVisible(summary, 200);
    await tester.tap(summary);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(_candidate.label), 150);
    expect(find.textContaining('30.00–120.00 FPS advertised'), findsOneWidget);
    expect(find.textContaining('Timing unverified'), findsOneWidget);
    expect(find.textContaining('elapsed-realtime clock declared'), findsOneWidget);
    expect(find.textContaining('stable timestamps'), findsNothing);
  });
}
