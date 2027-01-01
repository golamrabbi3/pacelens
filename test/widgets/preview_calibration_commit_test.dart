import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/platform_providers.dart';
import 'package:pacelens/core/platform/local_video_stamp_reader.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/domain/entities/manual_preview_point.dart';
import 'package:pacelens/domain/entities/preview_track.dart';
import 'package:pacelens/domain/entities/preview_calibration.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';
import 'package:pacelens/features/frame_preview/frame_preview_screen.dart';
import 'package:pacelens/features/frame_preview/frame_seek_controls.dart';
import 'package:pacelens/features/frame_preview/manual_preview_point_editor.dart';
import 'package:pacelens/features/frame_preview/measurement_window_controls.dart';
import 'package:pacelens/features/frame_preview/measurement_replay_panel.dart';
import 'package:pacelens/features/frame_preview/preview_evidence_panel.dart';
import 'package:pacelens/features/frame_preview/preview_point_review_list.dart';
import 'package:pacelens/features/frame_preview/preview_calibration_editor.dart';
import 'package:pacelens/features/frame_preview/timestamp_navigation_controls.dart';

import '../fixtures/preview_fixture.dart';

class _Source implements SelectedVideoFrameSource {
  _Source({this.withNativeTime = false});

  final bool withNativeTime;
  final requests = <Duration>[];
  Duration? holdAt;
  Completer<void>? hold;

  void pauseAt(Duration time) {
    holdAt = time;
    hold = Completer<void>();
  }

  void release() {
    hold?.complete();
    hold = null;
  }

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  }) async {
    requests.add(timestamp);
    if (timestamp == holdAt && hold != null) await hold!.future;
    return previewFixture(
      actualTimestampUs: timestamp.inMicroseconds,
      nativeTime: withNativeTime ? [timestamp.inMicroseconds, 1000000] : null,
    );
  }
}

class _Samples implements VideoTimestampSource {
  _Samples({this.withNativeTime = false});

  final bool withNativeTime;
  final requests = <Uri>[];

  @override
  Future<VideoTimestampIndex> load({
    required Uri videoUri,
    required Duration duration,
  }) async {
    requests.add(videoUri);
    const times = [0, 8000, 16000, 24000];
    return VideoTimestampIndex.fromMap({
      'timestampsUs': times,
      if (withNativeTime) 'nativeTimes': [for (final time in times) [time, 1000000]],
    }, duration: duration);
  }
}

Future<PreviewCalibrationEditor> _awaitEditor(WidgetTester tester) async {
  final finder = find.byType(PreviewCalibrationEditor);
  for (var attempt = 0; attempt < 50; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return tester.widget<PreviewCalibrationEditor>(finder);
  }
  throw StateError('Decoded preview editor did not appear.');
}

Future<PreviewCalibrationEditor> _open(WidgetTester tester, ProviderContainer container,
    {VideoMetadata? video}) async {
  final metadata = video ?? previewMetadata();
  container.read(analysisWorkflowProvider.notifier).loadImportedVideo(previewInspection(metadata));
  tester.view.physicalSize = const Size(960, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: FramePreviewScreen(metadata: metadata)),
  ));
  return _awaitEditor(tester);
}

PreviewCalibration _draft(PreviewCalibrationEditor editor, double distance, {SelectedVideoFrame? frame}) =>
    PreviewCalibration.create(
      metadata: editor.metadata, frame: frame ?? editor.preview.frame,
      pointA: const Offset(10, 20), pointB: const Offset(90, 20),
      knownDistanceMetres: distance,
    );

ProviderContainer _container({_Source? source, _Samples? samples}) {
  final container = ProviderContainer(overrides: [
    selectedVideoFrameSourceProvider.overrideWithValue(source ?? _Source()),
    videoTimestampSourceProvider.overrideWithValue(samples ?? _Samples()),
  ]);
  addTearDown(container.dispose);
  return container;
}

AnalysisWorkflowController _workflow(ProviderContainer container) =>
    container.read(analysisWorkflowProvider.notifier);

PreviewTrack _track(ProviderContainer container) =>
    container.read(analysisWorkflowProvider).previewTrack;

ManualPreviewPoint _point(PreviewCalibrationEditor editor, int timeUs, {double x = 30}) =>
    ManualPreviewPoint.create(
      metadata: editor.metadata,
      frame: previewFixture(
        actualTimestampUs: timeUs,
        nativeTime: editor.preview.frame.nativeTime == null ? null : [timeUs, 1000000],
      ),
      imagePoint: Offset(x, 30),
      status: PreviewPointStatus.accepted,
    );

Future<void> _seed(WidgetTester tester, ProviderContainer container,
    PreviewCalibrationEditor editor) async {
  final workflow = _workflow(container);
  expect(editor.onSave(_draft(editor, 5)), isTrue);
  for (final time in [0, 24000]) {
    expect(workflow.storePreviewPoint(editor.metadata, _point(editor, time)), PreviewTrackWriteStatus.saved);
  }
  await tester.pump();
}

PreviewPointReviewList _list(WidgetTester tester) =>
    tester.widget<PreviewPointReviewList>(find.byType(PreviewPointReviewList));

MeasurementWindowControls _window(WidgetTester tester) =>
    tester.widget<MeasurementWindowControls>(find.byType(MeasurementWindowControls));

ManualPreviewPointEditor _manual(WidgetTester tester) =>
    tester.widget<ManualPreviewPointEditor>(find.byType(ManualPreviewPointEditor));

Future<void> _completeWindow(WidgetTester tester, ProviderContainer container,
    PreviewCalibrationEditor editor) async {
  await _seed(tester, container, editor);
  final workflow = _workflow(container);
  workflow.selectPreviewBoundary(editor.metadata, _point(editor, 0).frameIdentity, MeasurementBoundary.start);
  workflow.selectPreviewBoundary(editor.metadata, _point(editor, 24000).frameIdentity, MeasurementBoundary.end);
  await tester.pump();
}

VoidCallback _replayStart(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Replay measurement window')).onPressed!;

VoidCallback _evidenceStart(WidgetTester tester) =>
    tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Recheck saved previews')).onPressed!;

MeasurementReplayPanel _replayPanel(WidgetTester tester) =>
    tester.widget<MeasurementReplayPanel>(find.byType(MeasurementReplayPanel));

Future<void> _awaitReplay(WidgetTester tester) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (!_replayPanel(tester).replay.frames.isBusy) return;
  }
  throw StateError('Replay request did not finish.');
}

Future<MeasurementReplayPanel> _beginReplay(WidgetTester tester) async {
  _replayStart(tester)();
  await tester.pump();
  await _awaitReplay(tester);
  return _replayPanel(tester);
}

FrameSeekControls _freeSeek(WidgetTester tester) =>
    tester.widget<FrameSeekControls>(find.byType(FrameSeekControls));

TimestampNavigationControls _timestamps(WidgetTester tester) =>
    tester.widget<TimestampNavigationControls>(find.byType(TimestampNavigationControls));

const _eight = Duration(microseconds: 8000);
const _sixteen = Duration(microseconds: 16000);

Future<void> _seekEight(WidgetTester tester) async {
  _freeSeek(tester).onSeek(_eight);
  await tester.pump();
  await _awaitEditor(tester);
}

Future<void> _loadSamples(WidgetTester tester) async {
  _timestamps(tester).onLoad();
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (_timestamps(tester).index != null) return;
  }
  throw StateError('Sample index did not load.');
}

ChoiceChip _modeChip(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));

Future<void> _trackingMode(WidgetTester tester) async {
  _modeChip(tester, 'Track object').onSelected!(true);
  await tester.pump();
}

PreviewGapReviewList _gaps(WidgetTester tester) =>
    tester.widget<PreviewGapReviewList>(find.byType(PreviewGapReviewList));

Future<PreviewTrackGap> _seedGap(WidgetTester tester, ProviderContainer container,
    PreviewCalibrationEditor editor) async {
  await _seed(tester, container, editor);
  final frame = previewFixture(actualTimestampUs: 16000, nativeTime: [16000, 1000000]);
  final gap = PreviewTrackGap(editor.metadata.uri, frame.identity);
  expect(_workflow(container).storePreviewGap(editor.metadata, gap), PreviewTrackWriteStatus.saved);
  await tester.pump();
  return gap;
}

Future<ManualPreviewPointEditor> _awaitTrackingEditor(WidgetTester tester) async {
  final finder = find.byType(ManualPreviewPointEditor);
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return tester.widget<ManualPreviewPointEditor>(finder);
  }
  throw StateError('Tracking editor did not appear.');
}

Future<void> _openSuggestionSeed(WidgetTester tester, _Source source) async {
  final container = _container(source: source, samples: _Samples(withNativeTime: true));
  final editor = await _open(tester, container);
  expect(editor.onSave(_draft(editor, 5)), isTrue);
  final gap = PreviewTrackGap(editor.metadata.uri, editor.preview.frame.identity);
  expect(_workflow(container).storePreviewGap(editor.metadata, gap), PreviewTrackWriteStatus.saved);
  expect(_workflow(container).storePreviewPoint(editor.metadata, _point(editor, 8000)), PreviewTrackWriteStatus.saved);
  await tester.pump();
  await _loadSamples(tester);
  await _seekEight(tester);
  await _trackingMode(tester);
}

VoidCallback _cancelAction(WidgetTester tester, String label) =>
    tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label)).onPressed!;

Future<VoidCallback> _startPausedSuggestion(WidgetTester tester, _Source source,
    {required bool assisted}) async {
  source.pauseAt(_sixteen);
  final editor = _manual(tester);
  final action = assisted ? editor.onReviewNext : editor.onSuggestNext;
  expect(action, isNotNull);
  final count = source.requests.length;
  action!();
  await _awaitRequest(tester, source, count);
  expect(source.requests.last, _sixteen);
  return _cancelAction(tester, assisted ? 'Stop assisted review' : 'Cancel suggestion');
}

Future<void> _awaitRequest(WidgetTester tester, _Source source, int previousCount) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (source.requests.length > previousCount) return;
  }
  throw StateError('Expected held fixture request did not start.');
}

Future<VideoMetadata> _stampedMetadata(WidgetTester tester) async {
  final directory = Directory.systemTemp.createTempSync('pacelens-motion-test-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final file = File('${directory.path}/fixture.mp4')..writeAsBytesSync([1]);
  final stamp = await tester.runAsync(() => readLocalVideoStamp(file.uri));
  return previewMetadata(uri: file.uri, localSource: stamp!);
}

Future<void> _openMotionSeed(WidgetTester tester, _Source source) async {
  final container = _container(source: source, samples: _Samples(withNativeTime: true));
  final editor = await _open(tester, container, video: await _stampedMetadata(tester));
  await _seed(tester, container, editor);
  await _loadSamples(tester);
  await _seekEight(tester);
  await _trackingMode(tester);
}

Future<VoidCallback> _startPausedMotion(WidgetTester tester, _Source source) async {
  source.pauseAt(Duration.zero);
  final count = source.requests.length;
  final action = _manual(tester).onScanMotion;
  expect(action, isNotNull);
  action!();
  await _awaitRequest(tester, source, count);
  expect(source.requests.last, Duration.zero);
  return _cancelAction(tester, 'Cancel motion scan');
}

Future<void> _releaseAndReturnToSeed(WidgetTester tester, _Source source) async {
  source.release();
  await _awaitTrackingEditor(tester);
  _freeSeek(tester).onSeek(_eight);
  await tester.pump();
  await _awaitTrackingEditor(tester);
}

void main() {
  testWidgets('calibration commit requires the displayed frame identity', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    expect(editor.onSave(_draft(editor, 5, frame: previewFixture(actualTimestampUs: 24000))), isFalse);
    expect(container.read(analysisWorkflowProvider).previewCalibration, isNull);
    final valid = _draft(editor, 5);
    expect(editor.onSave(valid), isTrue);
    expect(container.read(analysisWorkflowProvider).previewCalibration, same(valid));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old callback cannot overwrite replacement calibration on same frame', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    final replacement = _draft(editor, 8);
    container.read(analysisWorkflowProvider.notifier).storePreviewCalibration(editor.metadata, replacement);
    expect(editor.onSave(_draft(editor, 3)), isFalse);
    expect(container.read(analysisWorkflowProvider).previewCalibration, same(replacement));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old calibration callback cannot commit after same-frame reseek', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    tester.widget<FrameSeekControls>(find.byType(FrameSeekControls)).onSeek(Duration.zero);
    await tester.pump();
    final reopened = await _awaitEditor(tester);
    expect(reopened.preview.frame.identity, editor.preview.frame.identity);
    expect(editor.onSave(_draft(editor, 3)), isFalse);
    expect(reopened.onSave(_draft(reopened, 8)), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stale list deletion preserves corrected point', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _seed(tester, container, editor);
    final previous = _list(tester);
    final corrected = _point(editor, 0, x: 50);
    _workflow(container).storePreviewPoint(editor.metadata, corrected);
    previous.onDelete(previous.points.first);
    expect(_track(container).forFrame(corrected.frameIdentity), same(corrected));
    await tester.pump();
    _list(tester).onDelete(corrected);
    expect(_track(container).forFrame(corrected.frameIdentity), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stale manual editor deletion preserves corrected point', (tester) async {
    final container = _container();
    final calibrationEditor = await _open(tester, container);
    await _seed(tester, container, calibrationEditor);
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Track object')).onSelected!(true);
    await tester.pump();
    final editor = _manual(tester);
    final corrected = _point(calibrationEditor, 0, x: 50);
    _workflow(container).storePreviewPoint(calibrationEditor.metadata, corrected);
    expect(editor.onDelete(corrected.frameIdentity), isFalse);
    expect(_track(container).forFrame(corrected.frameIdentity), same(corrected));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old boundary selection cannot pick a newly displayed frame', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _seed(tester, container, editor);
    final previous = _window(tester);
    tester.widget<FrameSeekControls>(find.byType(FrameSeekControls)).onSeek(const Duration(microseconds: 24000));
    await tester.pump();
    final next = await _awaitEditor(tester);
    previous.onSelect(MeasurementBoundary.start);
    expect(_track(container).window.isEmpty, isTrue);
    _window(tester).onSelect(MeasurementBoundary.start);
    expect(_track(container).window.start, next.preview.frame.identity);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old clear action preserves replacement window', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _seed(tester, container, editor);
    _window(tester).onSelect(MeasurementBoundary.start);
    await tester.pump();
    final previous = _window(tester);
    _workflow(container).selectPreviewBoundary(editor.metadata, _point(editor, 24000).frameIdentity, MeasurementBoundary.end);
    previous.onClear();
    expect(_track(container).window.isComplete, isTrue);
    await tester.pump();
    _window(tester).onClear();
    expect(_track(container).window.isEmpty, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('retained start actions reject replacement reviewed track', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _completeWindow(tester, container, editor);
    final replay = _replayStart(tester);
    final evidence = _evidenceStart(tester);
    _workflow(container).storePreviewPoint(editor.metadata, _point(editor, 0, x: 50));
    replay();
    evidence();
    await tester.pump();
    expect(find.byType(MeasurementReplayPanel), findsNothing);
    expect(find.byType(PreviewEvidencePanel), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('replay is invalidated by replacement calibration even with same track', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _completeWindow(tester, container, editor);
    final panel = await _beginReplay(tester);
    expect(panel.replay.isCurrent(), isTrue);
    _workflow(container).storePreviewCalibration(editor.metadata, _draft(editor, 8));
    expect(panel.replay.isCurrent(), isFalse);
    expect(panel.replay.hasExactPreview, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('active replay rejects previously rendered evidence start', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _completeWindow(tester, container, editor);
    final evidence = _evidenceStart(tester);
    await _beginReplay(tester);
    evidence();
    await tester.pump();
    expect(find.byType(MeasurementReplayPanel), findsOneWidget);
    expect(find.byType(PreviewEvidencePanel), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('retained close action cannot dispose a later replay', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _completeWindow(tester, container, editor);
    final oldClose = (await _beginReplay(tester)).onClose;
    oldClose();
    await tester.pump();
    await _beginReplay(tester);
    oldClose();
    await tester.pump();
    expect(find.byType(MeasurementReplayPanel), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old free seek and index load are fenced by newer seek revision', (tester) async {
    final source = _Source();
    final samples = _Samples();
    await _open(tester, _container(source: source, samples: samples));
    final oldSeek = _freeSeek(tester);
    final oldIndex = _timestamps(tester);
    await _seekEight(tester);
    oldSeek.onSeek(_sixteen);
    oldIndex.onLoad();
    await tester.pump();
    expect(source.requests, [Duration.zero, _eight]);
    expect(samples.requests, isEmpty);
    await _loadSamples(tester);
    expect(samples.requests, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old indexed seek and invalid candidates do not request frames', (tester) async {
    final source = _Source();
    await _open(tester, _container(source: source));
    await _loadSamples(tester);
    final old = _timestamps(tester);
    expect(old.index, isNotNull);
    old.onSeek(_eight);
    await tester.pump();
    await _awaitEditor(tester);
    old.onSeek(_sixteen);
    _timestamps(tester).onSeek(const Duration(microseconds: 10001));
    await tester.pump();
    expect(source.requests, [Duration.zero, _eight]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disposed controls never start native work', (tester) async {
    final source = _Source();
    final samples = _Samples();
    await _open(tester, _container(source: source, samples: samples));
    final oldSeek = _freeSeek(tester);
    final oldIndex = _timestamps(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    oldSeek.onSeek(_eight);
    oldIndex.onLoad();
    oldIndex.onSeek(_sixteen);
    expect(source.requests, [Duration.zero]);
    expect(samples.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old navigation cannot disrupt active replay', (tester) async {
    final source = _Source();
    final samples = _Samples();
    final container = _container(source: source, samples: samples);
    final editor = await _open(tester, container);
    await _completeWindow(tester, container, editor);
    final oldSeek = _freeSeek(tester);
    final oldIndex = _timestamps(tester);
    final panel = await _beginReplay(tester);
    oldSeek.onSeek(_eight);
    oldIndex.onLoad();
    await tester.pump();
    expect(source.requests, [Duration.zero, Duration.zero]);
    expect(samples.requests, isEmpty);
    expect(panel.replay.hasExactPreview, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old mode choice cannot change mode after a new seek', (tester) async {
    final container = _container();
    final editor = await _open(tester, container);
    await _seed(tester, container, editor);
    final old = _modeChip(tester, 'Track object');
    await _seekEight(tester);
    old.onSelected!(true);
    await tester.pump();
    expect(find.byType(PreviewCalibrationEditor), findsOneWidget);
    await _trackingMode(tester);
    expect(find.byType(ManualPreviewPointEditor), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    old.onSelected!(true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old suggestion cannot start outside the reviewed editor', (tester) async {
    final source = _Source(withNativeTime: true);
    final samples = _Samples(withNativeTime: true);
    final container = _container(source: source, samples: samples);
    final editor = await _open(tester, container);
    await _seed(tester, container, editor);
    await _loadSamples(tester);
    await _trackingMode(tester);
    final old = _manual(tester);
    expect(old.onSuggestNext, isNotNull);
    _modeChip(tester, 'Calibration').onSelected!(true);
    await tester.pump();
    old.onSuggestNext!();
    await tester.pump();
    expect(find.text('Cancel suggestion'), findsNothing);
    expect(source.requests, [Duration.zero]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resolved gap callback never reopens an obsolete marker', (tester) async {
    final source = _Source(withNativeTime: true);
    final container = _container(source: source);
    final editor = await _open(tester, container);
    final gap = await _seedGap(tester, container, editor);
    final old = _gaps(tester);
    final accepted = _point(editor, 16000);
    expect(_workflow(container).storePreviewPoint(editor.metadata, accepted), PreviewTrackWriteStatus.saved);
    old.onReview(gap.frameIdentity);
    await tester.pump();
    expect(source.requests, [Duration.zero]);
    expect(_track(container).gaps, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('gap navigation requires the rendered seek revision', (tester) async {
    final source = _Source(withNativeTime: true);
    final container = _container(source: source);
    final editor = await _open(tester, container);
    final gap = await _seedGap(tester, container, editor);
    final old = _gaps(tester);
    await _seekEight(tester);
    old.onReview(gap.frameIdentity);
    await tester.pump();
    expect(source.requests, [Duration.zero, _eight]);
    _gaps(tester).onReview(gap.frameIdentity);
    await tester.pump();
    expect(source.requests, [Duration.zero, _eight, _sixteen]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('obsolete cancel cannot stop a later assisted request', (tester) async {
    final source = _Source(withNativeTime: true);
    await _openSuggestionSeed(tester, source);
    final old = await _startPausedSuggestion(tester, source, assisted: false);
    old();
    await _releaseAndReturnToSeed(tester, source);
    final current = await _startPausedSuggestion(tester, source, assisted: true);
    old();
    await tester.pump();
    expect(find.text('Stop assisted review'), findsOneWidget);
    expect(find.text('Suggestion cancelled.'), findsNothing);
    current();
    await tester.pump();
    expect(find.text('Suggestion cancelled.'), findsOneWidget);
    source.release();
    await _awaitTrackingEditor(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('obsolete assisted stop cannot cancel later single suggestion', (tester) async {
    final source = _Source(withNativeTime: true);
    await _openSuggestionSeed(tester, source);
    final old = await _startPausedSuggestion(tester, source, assisted: true);
    old();
    await _releaseAndReturnToSeed(tester, source);
    final current = await _startPausedSuggestion(tester, source, assisted: false);
    old();
    await tester.pump();
    expect(find.text('Cancel suggestion'), findsOneWidget);
    current();
    source.release();
    await _awaitTrackingEditor(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    old();
    current();
    expect(tester.takeException(), isNull);
  });

  testWidgets('obsolete motion cancel preserves a later pending scan', (tester) async {
    final source = _Source(withNativeTime: true);
    await _openMotionSeed(tester, source);
    final old = await _startPausedMotion(tester, source);
    old();
    source.release();
    await _awaitTrackingEditor(tester);
    final current = await _startPausedMotion(tester, source);
    old();
    await tester.pump();
    expect(find.text('Cancel motion scan'), findsOneWidget);
    current();
    await tester.pump();
    expect(find.text('Cancel motion scan'), findsNothing);
    source.release();
    await _awaitTrackingEditor(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    old();
    expect(tester.takeException(), isNull);
  });
}
