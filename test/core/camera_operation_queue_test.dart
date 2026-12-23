import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/camera_operation_queue.dart';

void main() {
  test('camera shutdown and reopening wait for in-flight initialization', () async {
    final queue = CameraOperationQueue();
    final initialized = Completer<void>();
    final actions = <String>[];
    final open = queue.run(() async {
      actions.add('initialize');
      await initialized.future;
      actions.add('initialized');
    });
    final close = queue.run(() async { actions.add('dispose'); });
    final reopen = queue.run(() async { actions.add('reopen'); });
    await Future<void>.delayed(Duration.zero);
    expect(actions, ['initialize']);
    initialized.complete();
    await Future.wait([open, close, reopen]);
    expect(actions, ['initialize', 'initialized', 'dispose', 'reopen']);
  });

  test('failure reaches caller without poisoning subsequent operations', () async {
    final queue = CameraOperationQueue();
    await expectLater(queue.run(() async => throw StateError('failed')),
        throwsStateError);
    var cleaned = false;
    await queue.run(() async { cleaned = true; });
    expect(cleaned, isTrue);
  });
}
