import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/domain/services/live_motion_tracker.dart';

const _tracker = LiveMotionTracker(minimumChangedPixels: 2, minimumComponentPixels: 2);

MotionFrame _frame(List<int> changed, {int value = 255}) {
  final values = Uint8List(50);
  for (final i in changed) {
    values[i] = value;
  }
  return MotionFrame(
    width: 10, height: 5, gridWidth: 10, gridHeight: 5, step: 1, values: values,
  );
}

void main() {
  test('single changed region retains historical centroid and coverage', () {
    final motion = _tracker.detect(_frame([]), _frame([27, 28, 37, 38]))!;
    expect(motion.x, closeTo(7.5 / 9, 0.001));
    expect(motion.leftX, closeTo(7 / 9, 0.001));
    expect(motion.rightX, closeTo(8 / 9, 0.001));
    expect(motion.coverage, closeTo(4 / 50, 0.001));
  });

  test('decimated grid preserves source coordinates rather than stretching to the edge', () {
    final previous = _decimatedFrame([]);
    final current = _decimatedFrame([4, 5]);
    final motion = _tracker.detect(previous, current)!;
    expect(motion.x, closeTo(4.5 / 10, 0.000001));
    expect(motion.leftX, closeTo(3 / 10, 0.000001));
    expect(motion.rightX, closeTo(6 / 10, 0.000001));
    expect(motion.coverage, 2 / 6);
  });

  test('grid coordinates outside the source raster fail closed', () {
    for (final frame in [
      _decimatedFrame([], width: 6),
      _decimatedFrame([], height: 3),
    ]) {
      expect(frame.isValid, isFalse);
      expect(_tracker.diagnose(frame, frame).status, MotionFrameStatus.invalidFrame);
    }
  });

  test('two qualifying regions refuse a centroid even when one is larger', () {
    final previous = _frame([]);
    expect(_tracker.detect(previous, _frame([0, 1, 27, 28, 37, 38])), isNull);
    expect(_tracker.detect(previous, _frame([0, 1, 27, 28])), isNull);
  });

  test('separated disappearing and appearing patches are ambiguous', () {
    expect(_tracker.detect(_frame([0, 1]), _frame([27, 28])), isNull);
  });

  test('small isolated noise contributes coverage but cannot replace region', () {
    final motion = _tracker.detect(_frame([]), _frame([0, 27, 28]))!;
    expect(motion.x, closeTo(7.5 / 9, 0.001));
    expect(motion.coverage, closeTo(3 / 50, 0.001));
  });

  test('preserves strict difference threshold and diagonal connectivity', () {
    final empty = _frame([]);
    expect(_tracker.detect(empty, _frame([0, 11], value: 22)), isNull);
    final motion = _tracker.detect(empty, _frame([0, 11], value: 23))!;
    expect(motion.x, closeTo(0.5 / 9, 0.001));
  });

  test('diagnostics retain actual coverage but never invent an ambiguous centroid', () {
    final previous = _frame([]);
    final ambiguous = _tracker.diagnose(previous, _frame([0, 1, 27, 28]));
    expect(ambiguous.status, MotionFrameStatus.ambiguous);
    expect(ambiguous.sample, isNull);
    expect(ambiguous.coverage, 4 / 50);
    final quiet = _tracker.diagnose(previous, _frame([0]));
    expect(quiet.status, MotionFrameStatus.noMotion);
    expect(quiet.coverage, 1 / 50);
    final detected = _tracker.diagnose(previous, _frame([0, 1]));
    expect(detected.status, MotionFrameStatus.detected);
    expect(detected.coverage, detected.sample!.coverage);
  });

  test('malformed buffers and oversized grids are rejected before allocation', () {
    const side = MotionFrame.maximumGridSide + 1;
    final large = MotionFrame(width: side, height: 1, gridWidth: side,
      gridHeight: 1, step: 1, values: Uint8List(side));
    final malformed = MotionFrame(width: 10, height: 5, gridWidth: 10,
      gridHeight: 5, step: 1, values: Uint8List(49));
    expect(_tracker.detect(large, large), isNull);
    expect(_tracker.detect(malformed, malformed), isNull);
  });
}

MotionFrame _decimatedFrame(List<int> changed, {int width = 11, int height = 7}) {
  final values = Uint8List(6);
  for (final index in changed) {
    values[index] = 255;
  }
  return MotionFrame(width: width, height: height, gridWidth: 3,
    gridHeight: 2, step: 3, values: values);
}
