import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/entities/frame_timing.dart';
import 'package:pacelens/domain/entities/video_frame.dart';
import 'package:pacelens/domain/services/motion_frame_pipeline.dart';
import 'package:pacelens/domain/services/live_motion_tracker.dart';

void main() {
  test('consecutive frames produce a motion observation', () {
    final pipeline = MotionFramePipeline(detect: _detect);
    expect(pipeline.observe(_frame(), _timing(0, 0)), isNull);
    expect(pipeline.observe(_frame(), _timing(1, 20))?.x, 0.5);
  });

  test('missing and malformed frames break continuity', () {
    final pipeline = MotionFramePipeline(detect: _detect);
    pipeline.observe(_frame(), _timing(0, 0));
    expect(pipeline.observe(null, _timing(1, 20)), isNull);
    expect(pipeline.observe(_frame(), _timing(2, 40)), isNull);
    expect(pipeline.observe(_frame(length: 1), _timing(3, 60)), isNull);
    expect(pipeline.observe(_frame(), _timing(4, 80)), isNull);
    expect(pipeline.observe(_frame(), _timing(5, 100)), isNotNull);
  });

  test('frame size change and gap never bridge old and new images', () {
    final pipeline = MotionFramePipeline(detect: _detect);
    pipeline.observe(_frame(), _timing(0, 0));
    expect(pipeline.observe(_frame(width: 8), _timing(1, 20)), isNull);
    expect(pipeline.observe(_frame(width: 8), _timing(2, 250)), isNull);
    expect(pipeline.observe(_frame(width: 8), _timing(3, 270)), isNotNull);
  });

  test('luma encoding change breaks differences even with equal geometry', () {
    final pipeline = MotionFramePipeline(detect: _detect);
    final luma = _frame(encoding: MotionPlaneEncoding.luma);
    final bgra = _frame(encoding: MotionPlaneEncoding.bgra);
    pipeline.observe(luma, _timing(0, 0));
    expect(pipeline.observe(bgra, _timing(1, 20)), isNull);
    expect(pipeline.observe(bgra, _timing(2, 40)), isNotNull);
  });

  test('typed pipeline separates priming, invalid input and discontinuity', () {
    final pipeline = MotionFramePipeline.diagnostic(
      diagnose: (_, _) => const MotionFrameResult.ambiguous(0.2),
    );
    expect(pipeline.observeDetailed(_frame(), _timing(-1, 0)).status, MotionFrameStatus.invalidFrame);
    expect(pipeline.observeDetailed(_frame(), _timing(0, 0)).status, MotionFrameStatus.awaitingPair);
    expect(pipeline.observeDetailed(_frame(), _timing(2, 20)).status, MotionFrameStatus.discontinuous);
    final result = pipeline.observeDetailed(_frame(), _timing(3, 40));
    expect(result.status, MotionFrameStatus.ambiguous);
    expect(result.coverage, 0.2);
    expect(result.sample, isNull);
    expect(pipeline.observeDetailed(null, _timing(4, 60)).status, MotionFrameStatus.invalidFrame);
    expect(pipeline.observeDetailed(_frame(), _timing(5, 80)).status, MotionFrameStatus.awaitingPair);
  });

  test('duplicate timestamps, dropped index and source changes break timing', () {
    final timing = _timing(1, 20);
    const gap = Duration(milliseconds: 100);
    expect(_timing(2, 20).isContinuousAfter(timing, gap), isFalse);
    expect(_timing(3, 40).isContinuousAfter(timing, gap), isFalse);
    expect(_timing(2, 40, source: FrameTimestampSource.sensorCapture)
        .isContinuousAfter(timing, gap), isFalse);
    expect(timing.isSensorTimestamp, isFalse);
  });

  test('video frames carry timestamp provenance without assuming sensor time', () {
    const source = VideoFrame(
      index: 0, timestamp: Duration.zero,
      width: 1280, height: 720, imageHandle: 'frame-handle',
      timestampSource: FrameTimestampSource.videoPresentation,
    );
    expect(source.timing.source, FrameTimestampSource.videoPresentation);
    expect(source.timing.isSensorTimestamp, isFalse);
  });
}

MotionFrame _frame({
  int width = 4, int length = 4, MotionPlaneEncoding? encoding,
}) => MotionFrame(
  width: width, height: 4, gridWidth: 2, gridHeight: 2,
  step: 2, values: Uint8List(length), encoding: encoding,
);

FrameTiming _timing(int index, int milliseconds, {
  FrameTimestampSource source = FrameTimestampSource.previewArrival,
}) => FrameTiming(
  index: index, timestamp: Duration(milliseconds: milliseconds), source: source,
);

MotionSample _detect(MotionFrame previous, MotionFrame current) =>
    const MotionSample(x: 0.5, leftX: 0.4, rightX: 0.6, coverage: 0.1);
