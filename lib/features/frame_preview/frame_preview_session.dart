import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/entities/video_frame.dart';
import '../../domain/services/selected_video_frame_source.dart';
import 'decoded_frame_preview.dart';

/// A single video, one outstanding request and one retained decoded preview.
class FramePreviewSession extends ChangeNotifier {
  FramePreviewSession({required this.metadata, required this.source});

  final VideoMetadata metadata;
  final SelectedVideoFrameSource source;

  bool _closed = false;
  bool _busy = false;
  String? _error;
  Duration _requestedTime = Duration.zero;
  DecodedFramePreview? _preview;

  bool get isBusy => _busy;
  String? get error => _error;
  Duration get requestedTime => _requestedTime;
  DecodedFramePreview? get preview => _preview;

  static bool canPreview(VideoMetadata metadata) =>
      metadata.uri.scheme == 'file' &&
      metadata.uri.host.isEmpty &&
      metadata.uri.path.startsWith('/') &&
      !metadata.uri.hasQuery &&
      !metadata.uri.hasFragment &&
      RegExp(r'\.(mov|mp4|m4v)$', caseSensitive: false).hasMatch(metadata.uri.path) &&
      metadata.duration > Duration.zero;

  bool accepts(Duration target) =>
      canPreview(metadata) && !target.isNegative && target < metadata.duration;

  Future<void> seek(Duration target) async {
    if (_closed || _busy) return;
    _begin(target);
    try {
      await _load(target);
    } on PlatformException catch (error) {
      _error = _nativeError(error);
    } catch (_) {
      _error = 'Frame preview could not be decoded. Try another time or clip.';
    } finally {
      _finish();
    }
  }

  String _nativeError(PlatformException error) => error.code == 'FRAME_BUSY'
      ? 'Another frame request is active. Try again.'
      : 'Native frame retrieval failed. Try another time or clip.';

  void _begin(Duration target) {
    _preview?.dispose();
    _preview = null;
    _requestedTime = target;
    _error = null;
    _busy = true;
    notifyListeners();
  }

  Future<void> _load(Duration target) async {
    if (!accepts(target)) {
      _error = 'Choose a time inside a local video file.';
      return;
    }
    final supported = await source.isSupported();
    if (_closed) return;
    if (!supported) {
      _error = 'Native preview is unavailable on this device.';
      return;
    }
    await _decode(target);
  }

  Future<void> _decode(Duration target) async {
    final frame = await source.frameAt(
      videoUri: metadata.uri,
      timestamp: target,
    );
    if (_closed) return;
    if (!accepts(frame.timestamp)) {
      throw const FormatException('Actual timestamp is outside the video.');
    }
    final decoded = await DecodedFramePreview.decode(frame);
    if (_closed) {
      decoded.dispose();
      return;
    }
    _preview = decoded;
  }

  void _finish() {
    _busy = false;
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _preview?.dispose();
    _preview = null;
    super.dispose();
  }
}
