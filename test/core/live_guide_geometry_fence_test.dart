import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/features/recording/live_guide_geometry_fence.dart';

const _description = CameraDescription(
  name: 'rear', lensDirection: CameraLensDirection.back, sensorOrientation: 90,
);

CameraValue _value({
  Size? size = const Size(640, 480),
  DeviceOrientation orientation = DeviceOrientation.landscapeLeft,
  DeviceOrientation? locked,
  bool initialized = true,
  bool streaming = false,
  bool paused = false,
}) => CameraValue(
  isInitialized: initialized, previewSize: size, isRecordingVideo: false,
  isTakingPicture: false, isStreamingImages: streaming, isRecordingPaused: false,
  flashMode: FlashMode.off, exposureMode: ExposureMode.auto, focusMode: FocusMode.auto,
  exposurePointSupported: true, focusPointSupported: true,
  deviceOrientation: orientation, description: _description,
  lockedCaptureOrientation: locked, isPreviewPaused: paused,
);

void main() {
  test('does not start on unavailable or invalid preview geometry', () {
    for (final value in [
      _value(initialized: false, size: null), _value(size: null), _value(size: Size.zero),
      _value(size: const Size(double.infinity, 480)), _value(paused: true),
    ]) {
      final camera = ValueNotifier(value);
      expect(LiveGuideGeometryFence.start(camera, () => fail('unexpected callback')), isNull);
      expect(camera.hasListeners, isFalse);
      camera.dispose();
    }
  });

  test('unrelated state changes preserve the geometry fence', () {
    final camera = ValueNotifier(_value());
    final fence = LiveGuideGeometryFence.start(camera, () => fail('geometry changed'))!;
    camera.value = _value(streaming: true);
    expect(fence.checkCurrent(), isTrue);
    fence.close();
    expect(camera.hasListeners, isFalse);
    camera.dispose();
  });

  test('transient orientation change latches even before the next frame', () {
    final camera = ValueNotifier(_value());
    var interruptions = 0;
    final fence = LiveGuideGeometryFence.start(camera, () => interruptions++)!;
    camera.value = _value(orientation: DeviceOrientation.landscapeRight);
    camera.value = _value();
    expect(fence.checkCurrent(), isFalse);
    expect(interruptions, 1);
    expect(camera.hasListeners, isFalse);
    camera.dispose();
  });

  for (final (name, changed) in [
    ('effective orientation', _value(locked: DeviceOrientation.landscapeRight)),
    ('preview size', _value(size: const Size(800, 600))),
    ('preview availability', _value(paused: true)),
  ]) {
    test('$name change interrupts the measurement', () {
      final camera = ValueNotifier(_value());
      var interruptions = 0;
      final fence = LiveGuideGeometryFence.start(camera, () => interruptions++)!;
      camera.value = changed;
      expect(fence.checkCurrent(), isFalse);
      expect(interruptions, 1);
      camera.dispose();
    });
  }

  test('device rotation interrupts even if the preview orientation is locked', () {
    const locked = DeviceOrientation.landscapeLeft;
    final camera = ValueNotifier(_value(locked: locked));
    var interruptions = 0;
    final fence = LiveGuideGeometryFence.start(camera, () => interruptions++)!;
    camera.value = _value(locked: locked, orientation: DeviceOrientation.landscapeRight);
    expect(fence.checkCurrent(), isFalse);
    expect(interruptions, 1);
    camera.dispose();
  });

  test('explicit stop detaches and a fresh measurement can start', () {
    final camera = ValueNotifier(_value());
    final first = LiveGuideGeometryFence.start(camera, () => fail('closed fence notified'))!;
    first.close();
    camera.value = _value(orientation: DeviceOrientation.portraitUp);
    final second = LiveGuideGeometryFence.start(camera, () => fail('geometry changed'))!;
    expect(first.checkCurrent(), isFalse);
    expect(second.checkCurrent(), isTrue);
    second.close();
    camera.dispose();
  });

  test('an already active stream cannot establish a new run', () {
    final camera = ValueNotifier(_value(streaming: true));
    final fence = LiveGuideGeometryFence.start(camera, () => fail('unexpected callback'));
    expect(fence, isNull);
    expect(camera.hasListeners, isFalse);
    camera.dispose();
  });

  test('an observed stream end latches even when streaming resumes', () {
    final camera = ValueNotifier(_value());
    var interruptions = 0;
    final fence = LiveGuideGeometryFence.start(camera, () => interruptions++)!;
    camera.value = _value(streaming: true);
    camera.value = _value();
    camera.value = _value(streaming: true);
    expect(fence.checkCurrent(), isFalse);
    expect(interruptions, 1);
    expect(camera.hasListeners, isFalse);
    camera.dispose();
  });

  test('closed stream callbacks cannot submit frames to a fresh run', () {
    final camera = ValueNotifier(_value());
    final first = LiveGuideGeometryFence.start(camera, () => fail('closed fence notified'))!;
    final frames = <int>[];
    final stale = first.bindFrame<int>(frames.add);
    stale(1);
    first.close();
    final second = LiveGuideGeometryFence.start(camera, () => fail('geometry changed'))!;
    stale(2);
    second.bindFrame<int>(frames.add)(3);
    expect(frames, [1, 3]);
    second.close();
    camera.dispose();
  });

  test('invalidated stream callback cannot submit subsequent frames', () {
    final camera = ValueNotifier(_value());
    var interruptions = 0;
    final fence = LiveGuideGeometryFence.start(camera, () => interruptions++)!;
    final frames = <int>[];
    final callback = fence.bindFrame<int>(frames.add);
    camera.value = _value(streaming: true);
    callback(1);
    camera.value = _value();
    callback(2);
    expect(frames, [1]);
    expect(interruptions, 1);
    camera.dispose();
  });
}
