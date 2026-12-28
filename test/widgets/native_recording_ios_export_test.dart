import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/camera_capture_profile.dart';
import 'package:pacelens/features/recording/native_recording_screen.dart';

import '../fixtures/ios_capture_evidence_fixture.dart';

const _camera = MethodChannel('pacelens/high_speed_camera');
const _export = MethodChannel('pacelens/report_export');
const _profile = CameraCaptureProfile(
  cameraId: 'test', width: 16, height: 8, minimumFps: 120, maximumFps: 120,
  isHighSpeed: true, supportsStableTimestamps: false, nativeFormatId: 'ios-v1:test',
);

void _mock(MethodChannel channel, Future<Object?> Function(MethodCall)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);
}

Future<Object?> _capture(MethodCall call) async => switch (call.method) {
  'requestRecordingPermission' => true,
  'initialize' || 'startRecording' || 'dispose' => null,
  'getRecordingStatus' => 'pending',
  'stopRecording' => _recordingFixture(),
  _ => throw StateError('Unexpected camera method: ${call.method}'),
};

Map<String, Object?> _recordingFixture() =>
    iosRecordingFixture()..['cameraProfile'] = _profile.toMap();

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _openCollected(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(900, 1800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const ProviderScope(
    child: MaterialApp(home: NativeRecordingScreen(profile: _profile)),
  ));
  expect(find.text('Save MP4 copy'), findsNothing);
  await _tap(tester, 'Grant camera permission');
  await _tap(tester, 'Start native capture');
  await _tap(tester, 'Stop / collect clip');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    _mock(_camera, _capture);
  });
  tearDown(() {
    _mock(_camera, null);
    _mock(_export, null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('collected iOS clip exposes explicit export and waits for native result', (tester) async {
    final pending = Completer<bool>();
    final requests = <MethodCall>[];
    _mock(_export, (call) {
      requests.add(call);
      return pending.future;
    });
    await _openCollected(tester);
    expect(requests, isEmpty);
    expect(find.text('Save MP4 copy'), findsOneWidget);
    await _tap(tester, 'Save MP4 copy');
    expect(requests.single.method, 'saveNativeDebugClip');
    expect(requests.single.arguments, iosRecordingFixture()['uri']);
    expect(find.text('Preview & calibrate clip'), findsNothing);
    expect(find.text('Discard clip'), findsNothing);
    expect(find.text('MP4 copy saved.'), findsNothing);
    final busy = find.ancestor(of: find.text('Saving MP4…'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton));
    expect(tester.widget<OutlinedButton>(busy).onPressed, isNull);
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('MP4 copy saved.'), findsOneWidget);
    expect(find.text('Preview & calibrate clip'), findsOneWidget);
    expect(find.text('Discard clip'), findsOneWidget);
    expect(find.text('Save MP4 copy'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
