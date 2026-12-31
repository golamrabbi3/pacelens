import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef _GuideGeometry = ({
  Size size,
  DeviceOrientation deviceOrientation,
  DeviceOrientation previewOrientation,
});

/// The preview widget and measurement fence use the same orientation selection.
DeviceOrientation effectiveCameraPreviewOrientation(CameraValue value) =>
    value.isRecordingVideo
        ? value.recordingOrientation!
        : (value.previewPauseOrientation ??
            value.lockedCaptureOrientation ??
            value.deviceOrientation);

_GuideGeometry? _geometry(CameraValue value) {
  final size = value.previewSize;
  if (!value.isInitialized || value.isRecordingVideo || value.isPreviewPaused ||
      value.errorDescription != null || size == null || size.isEmpty ||
      !size.width.isFinite || !size.height.isFinite) return null;
  return (size: size, deviceOrientation: value.deviceOrientation,
    previewOrientation: effectiveCameraPreviewOrientation(value));
}

/// Latches the first observed camera geometry change, even if the camera state
/// returns to its initial value before another image callback arrives.
class LiveGuideGeometryFence {
  LiveGuideGeometryFence._(this._camera, this._initial, this._onInvalidated) {
    _camera.addListener(_check);
  }

  final ValueListenable<CameraValue> _camera;
  final _GuideGeometry _initial;
  final VoidCallback _onInvalidated;
  bool _active = true;

  static LiveGuideGeometryFence? start(
    ValueListenable<CameraValue> camera, VoidCallback onInvalidated,
  ) {
    final geometry = _geometry(camera.value);
    return geometry == null ? null
        : LiveGuideGeometryFence._(camera, geometry, onInvalidated);
  }

  bool checkCurrent() {
    _check();
    return _active;
  }

  void _check() {
    if (!_active || _geometry(_camera.value) == _initial) return;
    close();
    _onInvalidated();
  }

  void close() {
    if (!_active) return;
    _active = false;
    _camera.removeListener(_check);
  }
}
