import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/native_video_inspector.dart';
import 'package:pacelens/core/platform/platform_providers.dart';
import 'package:pacelens/domain/entities/measurement_profile.dart';
import 'package:pacelens/domain/entities/video_inspection_result.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';
import 'package:pacelens/features/measurement/measurement_profile_controller.dart';
import 'package:pacelens/features/video_import/video_import_screen.dart';

import '../fixtures/preview_fixture.dart';

class _PendingImport implements NativeVideoInspector {
  final picker = Completer<Uri?>();
  final inspector = Completer<VideoInspectionResult>();
  final requests = <Uri>[];

  @override
  Future<VideoInspectionResult> inspect(Uri uri) {
    requests.add(uri);
    return inspector.future;
  }
}

final _video = previewInspection(previewMetadata());
final _replacement = previewInspection(
  previewMetadata(uri: Uri.file('/tmp/replacement.mp4')),
);

ProviderContainer _container(_PendingImport pending) {
  final container = ProviderContainer(overrides: [
    nativeVideoInspectorProvider.overrideWithValue(pending),
  ]);
  addTearDown(container.dispose);
  return container;
}

Future<void> _start(
  WidgetTester tester,
  ProviderContainer container,
  _PendingImport pending,
) async {
  tester.view.physicalSize = const Size(960, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: VideoImportScreen(pickVideo: () => pending.picker.future),
      ),
    ),
  );
  await tester.ensureVisible(find.text('Choose local video'));
  await tester.tap(find.text('Choose local video'));
  await tester.pump();
}

void _replace(ProviderContainer container) =>
    container.read(analysisWorkflowProvider.notifier).loadImportedVideo(_replacement);

Future<void> _pick(WidgetTester tester, _PendingImport pending) async {
  pending.picker.complete(_video.metadata.uri);
  await tester.pump();
}

Future<void> _finish(WidgetTester tester, _PendingImport pending) async {
  pending.inspector.complete(_video);
  await tester.pumpAndSettle();
}

void _expectReplacement(ProviderContainer container) =>
    expect(container.read(analysisWorkflowProvider).metadata, same(_replacement.metadata));

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is FilledButton),
);

// Declarative test registration.
void main() {
  testWidgets('disposed picker never starts native inspection', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    await _start(tester, container, pending);
    await tester.pumpWidget(const SizedBox());
    await _pick(tester, pending);
    expect(pending.requests, isEmpty);
    expect(tester.takeException(), isNull);
    expect(container.read(analysisWorkflowProvider).metadata, isNull);
  });

  testWidgets('disposed inspection never commits', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    await _start(tester, container, pending);
    await _pick(tester, pending);
    expect(pending.requests, [_video.metadata.uri]);
    await tester.pumpWidget(const SizedBox());
    await _finish(tester, pending);
    expect(tester.takeException(), isNull);
    expect(container.read(analysisWorkflowProvider).metadata, isNull);
  });

  testWidgets('workflow replacement during picker prevents inspection', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    await _start(tester, container, pending);
    _replace(container);
    await _pick(tester, pending);
    expect(pending.requests, isEmpty);
    _expectReplacement(container);
    expect(find.textContaining('Analysis changed during import'), findsOneWidget);
  });

  testWidgets('workflow replacement during inspection prevents stale commit', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    await _start(tester, container, pending);
    await _pick(tester, pending);
    _replace(container);
    await _finish(tester, pending);
    _expectReplacement(container);
    expect(find.textContaining('Analysis changed during import'), findsOneWidget);
  });

  testWidgets('successful import retains chosen starting profile', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    final profile = container.read(measurementProfileProvider.notifier);
    profile.select(MeasurementProfileId.manual);
    await _start(tester, container, pending);
    profile.select(MeasurementProfileId.cricket);
    await _pick(tester, pending);
    await _finish(tester, pending);
    final result = container.read(analysisWorkflowProvider);
    expect(result.metadata, same(_video.metadata));
    expect(result.profileId, MeasurementProfileId.manual);
  });

  testWidgets('replaced workflow cannot expose the previous import card', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    await _start(tester, container, pending);
    await _pick(tester, pending);
    await _finish(tester, pending);
    expect(find.text('Preview frames & calibrate'), findsOneWidget);
    _replace(container);
    await tester.pumpAndSettle();
    expect(find.text('Preview frames & calibrate'), findsNothing);
    _expectReplacement(container);
  });

  testWidgets('both import actions are disabled while the picker is pending', (tester) async {
    final pending = _PendingImport();
    final container = _container(pending);
    await _start(tester, container, pending);
    final choose = _button('Choose local video');
    expect(tester.widget<FilledButton>(choose).onPressed, isNull);
    final synthetic = _button('Use synthetic debug video');
    await tester.ensureVisible(synthetic);
    expect(tester.widget<FilledButton>(synthetic).onPressed, isNull);
    pending.picker.complete(null);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(synthetic).onPressed, isNotNull);
    expect(pending.requests, isEmpty);
  });
}
