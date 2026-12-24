import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_track.dart';
import 'frame_preview_session.dart';

/// Sequential review of saved accepted samples, not continuous video playback.
/// Borrows the existing session; it never owns a second image or caches frames.
class PreviewReplayController extends ChangeNotifier {
  PreviewReplayController({
    required this.frames,
    required this.track,
    required this.isCurrent,
  }) : points = List.unmodifiable(track.windowAcceptedPoints) {
    if (points.length < 2 || points.any(_outsideSession)) {
      throw ArgumentError('Select a complete window for the current video first.');
    }
  }

  bool _outsideSession(ManualPreviewPoint point) =>
      point.videoUri != frames.metadata.uri || !frames.accepts(point.timestamp);

  static const reviewDelay = Duration(milliseconds: 500);
  final FramePreviewSession frames;
  final PreviewTrack track;
  final bool Function() isCurrent;
  final List<ManualPreviewPoint> points;

  Timer? _timer;
  int _index = 0;
  bool _playing = false;
  bool _closed = false;

  int get index => _index;
  ManualPreviewPoint get current => points[_index];
  bool get isPlaying => _playing;
  bool get atEnd => _index == points.length - 1;
  bool get hasExactPreview =>
      !_closed && isCurrent() && frames.preview?.frame.identity == current.frameIdentity;

  Future<void> seek(int index) async {
    if (_closed || frames.isBusy) return;
    if (!isCurrent()) {
      pause();
      return;
    }
    if (index < 0 || index >= points.length) return;
    _timer?.cancel();
    _index = index;
    final request = frames.seekSavedFrame(current.frameIdentity);
    notifyListeners();
    await request;
    if (!_closed) _scheduleNext();
  }

  void play() {
    if (_closed || _playing || frames.isBusy || !isCurrent()) return;
    _playing = true;
    notifyListeners();
    if (hasExactPreview && !atEnd) {
      _scheduleNext();
    } else {
      unawaited(seek(atEnd ? 0 : _index));
    }
  }

  void _scheduleNext() {
    if (!_playing) return;
    if (!hasExactPreview || atEnd) {
      pause();
      return;
    }
    _timer = Timer(reviewDelay, () => unawaited(seek(_index + 1)));
  }

  void pause() {
    _timer?.cancel();
    _timer = null;
    if (_closed || !_playing) return;
    _playing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _playing = false;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
