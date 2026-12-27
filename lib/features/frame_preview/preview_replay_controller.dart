import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import 'frame_preview_session.dart';

/// A saved review sample. An unresolved entry deliberately has no marker.
class PreviewReplayEntry {
  PreviewReplayEntry.accepted(ManualPreviewPoint point)
      : frameIdentity = point.frameIdentity, videoUri = point.videoUri, imagePoint = point.imagePoint;
  PreviewReplayEntry.unresolved(PreviewTrackGap gap)
      : frameIdentity = gap.frameIdentity, videoUri = gap.videoUri, imagePoint = null;

  final PreviewFrameIdentity frameIdentity;
  final Uri videoUri;
  final Offset? imagePoint;
  Duration get timestamp => frameIdentity.timestamp;
  bool get isUnresolved => imagePoint == null;
}

/// Sequential review of accepted and unresolved samples, not video playback.
/// Borrows the existing session; it never owns a second image or caches frames.
class PreviewReplayController extends ChangeNotifier {
  PreviewReplayController({
    required this.frames,
    required this.track,
    required this.isCurrent,
  }) : points = List.unmodifiable(track.windowAcceptedPoints),
       entries = _entries(track) {
    if (points.length < 2 || entries.any(_outsideSession)) {
      throw ArgumentError('Select a complete window for the current video first.');
    }
  }

  static List<PreviewReplayEntry> _entries(PreviewTrack track) {
    final entries = [
      ...track.windowAcceptedPoints.map(PreviewReplayEntry.accepted),
      ...track.windowGaps.map(PreviewReplayEntry.unresolved),
    ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return List.unmodifiable(entries);
  }

  bool _outsideSession(PreviewReplayEntry entry) =>
      entry.videoUri != frames.metadata.uri || !frames.accepts(entry.timestamp);

  static const reviewDelay = Duration(milliseconds: 500);
  final FramePreviewSession frames;
  final PreviewTrack track;
  final bool Function() isCurrent;
  final List<ManualPreviewPoint> points;
  final List<PreviewReplayEntry> entries;

  Timer? _timer;
  int _index = 0;
  bool _playing = false;
  bool _closed = false;

  int get index => _index;
  PreviewReplayEntry get current => entries[_index];
  bool get isPlaying => _playing;
  bool get atEnd => _index == entries.length - 1;
  bool get hasExactPreview =>
      !_closed && isCurrent() && frames.preview?.frame.identity == current.frameIdentity;

  Future<void> seek(int index) async {
    if (_closed || frames.isBusy) return;
    if (!isCurrent()) {
      pause();
      return;
    }
    if (index < 0 || index >= entries.length) return;
    _timer?.cancel();
    _index = index;
    final request = frames.seekSavedFrame(current.frameIdentity);
    notifyListeners();
    await request;
    if (!_closed) _scheduleNext();
  }

  void play() {
    if (_closed || _playing || frames.isBusy || !isCurrent() || current.isUnresolved) return;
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
    if (!hasExactPreview || atEnd || current.isUnresolved) {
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
