import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/frame_preview/frame_preview_session.dart';
import 'package:pacelens/features/frame_preview/preview_evidence_controller.dart';
import 'package:pacelens/features/frame_preview/preview_evidence_panel.dart';
import 'package:pacelens/features/frame_preview/preview_scene_bundle_actions.dart';

import '../fixtures/mapped_trajectory_fixture.dart';
import '../fixtures/preview_evidence_fixture.dart';
import '../fixtures/preview_fixture.dart';
import '../fixtures/preview_replay_fixture.dart';
import '../fixtures/preview_scene_fixture.dart';

Widget _panel(PreviewEvidenceController controller) => MaterialApp(
  home: Scaffold(body: PreviewEvidencePanel(controller: controller, onClose: () {})),
);

void main() {
  testWidgets('matched snapshot is not a physical validation and stale result is hidden', (tester) async {
    var current = true;
    final frames = FramePreviewSession(
      metadata: previewMetadata(), source: ReplayTestSource(exactEvidenceFrame),
    );
    final controller = PreviewEvidenceController(
      plan: evidencePlan(frames.metadata), frames: frames, isCurrent: () => current,
    );
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    await tester.runAsync(controller.start);
    await tester.pumpWidget(_panel(controller));
    expect(find.text('3 of 3 unique previews matched'), findsOneWidget);
    expect(find.textContaining('Not a device timing'), findsOneWidget);
    expect(find.text('Insufficient distributed reference texture for scene comparison.'), findsOneWidget);
    expect(find.textContaining('Reimport the local video'), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
    expect(find.text('Copy JSON report'), findsOneWidget);
    expect(find.text('Stage private PNG bundle'), findsNothing);
    current = false;
    await tester.pumpWidget(_panel(controller));
    expect(find.text('Evidence changed. Start a new recheck.'), findsOneWidget);
    expect(find.textContaining('unique previews matched'), findsNothing);
    expect(find.text('Scene appearance check'), findsNothing);
    expect(find.textContaining('Reimport the local video'), findsNothing);
    expect(find.text('Copy JSON report'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('repetitive scene texture does not report a zero offset', (tester) async {
    final frames = FramePreviewSession(
      metadata: previewMetadata(),
      source: ReplayTestSource((time) async => scenePreview(time.inMicroseconds)),
    );
    final controller = PreviewEvidenceController(
      plan: scenePlan(frames.metadata), frames: frames, isCurrent: () => true,
    );
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    await tester.runAsync(controller.start);
    await tester.pumpWidget(_panel(controller));
    expect(find.text('No coherent integer offset in the bounded patch search.'), findsOneWidget);
    expect(find.textContaining('Largest: (0, 0)'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('private staging controls distinguish staged from exported and allow deletion', (tester) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final parent = await tester.runAsync(() => Directory.systemTemp.createTemp('pacelens-scene-widget-'));
    final frames = FramePreviewSession(metadata: previewMetadata(localSource: mappedStamp),
      source: ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds)),
      stampReader: (_) async => mappedStamp, timestampSource: MappedTimestampSource());
    final controller = PreviewEvidenceController(plan: mappedTrajectoryPlan(frames.metadata),
      frames: frames, isCurrent: () => true, bundleCache: () async => parent!);
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    addTearDown(() => parent!.delete(recursive: true));
    await tester.runAsync(controller.start);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(
      listenable: controller, builder: (context, child) => PreviewSceneBundleActions(controller: controller),
    ))));
    expect(find.text('Stage private PNG bundle'), findsOneWidget);
    expect(find.textContaining('Images may contain sensitive content'), findsOneWidget);
    await tester.runAsync(controller.stageSceneBundle);
    await tester.pump();
    expect(find.textContaining('Private bundle staged locally'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.text('Delete staged previews'), findsOneWidget);
    expect(find.text('Save TAR archive'), findsOneWidget);
    expect(find.textContaining('destination may sync'), findsOneWidget);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PreviewSceneBundleActions(controller: controller))));
    expect(find.text('Save TAR archive'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(
      listenable: controller, builder: (context, child) => PreviewSceneBundleActions(controller: controller),
    ))));
    await tester.runAsync(controller.discardSceneBundle);
    await tester.pump();
    expect(find.text('Stage private PNG bundle'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('mapped quality report shows retained coverage and short span without a speed', (tester) async {
    final frames = FramePreviewSession(
      metadata: previewMetadata(localSource: mappedStamp),
      source: ReplayTestSource((time) async => trajectoryFrame(time.inMicroseconds)),
      stampReader: (_) async => mappedStamp, timestampSource: MappedTimestampSource(),
    );
    final controller = PreviewEvidenceController(
      plan: mappedTrajectoryPlan(frames.metadata), frames: frames, isCurrent: () => true,
    );
    addTearDown(frames.dispose);
    addTearDown(controller.dispose);
    await tester.runAsync(() async {
      await frames.loadTimestampIndex();
      await controller.start();
    });
    await tester.pumpWidget(_panel(controller));
    expect(find.text('Retained 4 of 4 accepted points'), findsOneWidget);
    expect(find.text('Retained sample candidates: 4 of 5'), findsOneWidget);
    expect(find.text('Retained time span is too short.'), findsOneWidget);
    expect(find.text('Perpendicular span: 300.00 mm'), findsOneWidget);
    expect(find.text('Maximum backtrack: 0.00 mm'), findsOneWidget);
    expect(find.text('One-bin edit scenario (not an accuracy interval)'), findsOneWidget);
    expect(find.text('Invalid mapped calibration edits: 0 of 81'), findsOneWidget);
    expect(find.text('Signed boundary displacement: 254.98 to 346.71 mm'), findsOneWidget);
    expect(find.text('Retained points deviate sideways from the calibration direction.'), findsOneWidget);
    expect(find.textContaining('No speed estimate available'), findsOneWidget);
    expect(find.text('Debug projected rate (not a physical speed measurement)'), findsOneWidget);
    expect(find.text('Review every indexed candidate and resolve excluded points.'), findsOneWidget);
    expect(find.textContaining('km/h along calibration axis'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
