import 'package:camera/camera.dart';

import '../../domain/services/open_cv_motion_tracker.dart';
import '../../domain/services/preview_motion_sampler.dart';

MotionFrame? sampleCameraMotionFrame(CameraImage image) {
  if (image.planes.isEmpty) return null;
  final encoding = _encoding(image.format.group);
  if (encoding == null) return null;
  final plane = image.planes.first;
  return PreviewMotionSampler(
    width: image.width, height: image.height, rowStride: plane.bytesPerRow,
    pixelStride: plane.bytesPerPixel ?? (encoding == MotionPlaneEncoding.bgra ? 4 : 1),
    encoding: encoding, bytes: plane.bytes,
  ).sample();
}

MotionPlaneEncoding? _encoding(ImageFormatGroup group) => switch (group) {
  ImageFormatGroup.yuv420 => MotionPlaneEncoding.luma,
  ImageFormatGroup.bgra8888 => MotionPlaneEncoding.bgra,
  _ => null,
};
