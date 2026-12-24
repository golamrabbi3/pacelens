import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/native_presentation_time.dart';
import 'package:pacelens/core/platform/platform_providers.dart';
import 'package:pacelens/domain/entities/selected_video_frame.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/entities/video_timestamp_index.dart';
import 'package:pacelens/domain/services/selected_video_frame_source.dart';
import 'package:pacelens/domain/services/video_timestamp_source.dart';
import 'package:pacelens/features/analysis/analysis_controller.dart';
import 'package:pacelens/features/frame_preview/frame_preview_screen.dart';
import 'package:pacelens/features/frame_preview/frame_preview_viewport.dart';

import '../fixtures/preview_fixture.dart';

class _MismatchSource implements SelectedVideoFrameSource {
  final requests = <Duration>[];

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<SelectedVideoFrame> frameAt({
    required Uri videoUri,
    required Duration timestamp,
    NativePresentationTime? nativeTime,
  }) async {
    requests.add(timestamp);
    if (timestamp == Duration.zero) {
      throw PlatformException(code: 'FRAME_PREVIEW_FAILED');
    }
    return previewFixture(actualTimestampUs: 16000);
  }
}

class _SampleSource implements VideoTimestampSource {
  final requests = <Uri>[];

  @override
  Future<VideoTimestampIndex> load({
    required Uri videoUri,
    required Duration duration,
  }) async {
    requests.add(videoUri);
    return VideoTimestampIndex.fromMap(
      {'timestampsUs': [0, 8000, 16000]},
      duration: duration,
    );
  }
}

Widget _screen(ProviderContainer container, VideoMetadata metadata) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: FramePreviewScreen(metadata: metadata)),
    );

ProviderContainer _container(_MismatchSource source, _SampleSource samples) =>
    ProviderContainer(overrides: [
      selectedVideoFrameSourceProvider.overrideWithValue(source),
      videoTimestampSourceProvider.overrideWithValue(samples),
    ]);

void _import(ProviderContainer container, VideoMetadata metadata) =>
    container.read(analysisWorkflowProvider.notifier)
        .loadImportedVideo(previewInspection(metadata));

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  ProviderContainer container,
  VideoMetadata metadata,
) async {
  _import(container, metadata);
  await tester.pumpWidget(_screen(container, metadata));
  await tester.pumpAndSettle();
}

// Declarative test registration.
void main() {
  testWidgets('mismatched sample never opens an editor and leaves track unchanged', (tester) async {
    final source = _MismatchSource();
    final container = _container(source, _SampleSource());
    addTearDown(container.dispose);
    final metadata = previewMetadata();
    await _open(tester, container, metadata);
    await _tap(tester, 'Load sample timestamps');
    await _tap(tester, 'Next sample');
    expect(source.requests.last.inMicroseconds, 8000);
    expect(find.textContaining('No exact preview'), findsOneWidget);
    expect(find.byType(FramePreviewViewport), findsNothing);
    expect(container.read(analysisWorkflowProvider).previewTrack.points, isEmpty);
  });

  testWidgets('replacement import discards previously loaded sample candidates', (tester) async {
    final samples = _SampleSource();
    final container = _container(_MismatchSource(), samples);
    addTearDown(container.dispose);
    final first = previewMetadata();
    await _open(tester, container, first);
    await _tap(tester, 'Load sample timestamps');
    final second = previewMetadata(uri: Uri.file('/tmp/second.mp4'));
    await _open(tester, container, second);
    expect(find.text('Load sample timestamps'), findsOneWidget);
    expect(find.text('Previous sample'), findsNothing);
    await _tap(tester, 'Load sample timestamps');
    expect(samples.requests, [first.uri, second.uri]);
  });
}
