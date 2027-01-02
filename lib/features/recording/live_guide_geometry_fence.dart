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
  bool _streamSeen = false;

  static LiveGuideGeometryFence? start(
    ValueListenable<CameraValue> camera, VoidCallback onInvalidated,
  ) {
    final value = camera.value;
    if (value.isStreamingImages) return null;
    final geometry = _geometry(value);
    return geometry == null ? null
        : LiveGuideGeometryFence._(camera, geometry, onInvalidated);
  }

  bool checkCurrent() {
    _check();
    return _active;
  }

  /// Each stream callback captures its own run, not the current screen run.
  void Function(T) bindFrame<T>(void Function(T) onFrame) => (frame) {
    if (checkCurrent()) onFrame(frame);
  };

  void _check() {
    if (!_active) return;
    final value = _camera.value;
    if (_geometry(value) != _initial ||
        (_streamSeen && !value.isStreamingImages)) {
      close();
      _onInvalidated();
      return;
    }
    _streamSeen = _streamSeen || value.isStreamingImages;
  }

  void close() {
    if (!_active) return;
    _active = false;
    _camera.removeListener(_check);
  }
}
