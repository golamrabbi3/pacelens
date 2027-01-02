import 'package:flutter/services.dart';

/// Native owner terminal snapshots; pending does not prove active recording.
enum NativeRecordingStatus { pending, ready, failed, inactive, unavailable }

typedef NativeRecordingStatusReader = Future<NativeRecordingStatus> Function();

abstract interface class NativeRecordingAccess {
  Future<bool> requestPermission();
  Future<bool> discard(Uri uri);
  Future<bool> retainForPreview(Uri uri);
  Future<bool> releasePreview(Uri uri);
}

class MethodChannelNativeRecordingAccess implements NativeRecordingAccess {
  const MethodChannelNativeRecordingAccess({
    MethodChannel channel = const MethodChannel('pacelens/high_speed_camera'),
  }) : _channel = channel;

  final MethodChannel _channel;

  /// Exposed by the iOS debug bridge only. Reject unknown wire values.
  Future<NativeRecordingStatus> readStatus() async {
    final raw = await _channel.invokeMethod<String>('getRecordingStatus');
    return switch (raw) {
      'pending' => NativeRecordingStatus.pending,
      'ready' => NativeRecordingStatus.ready,
      'failed' => NativeRecordingStatus.failed,
      'inactive' => NativeRecordingStatus.inactive,
      _ => throw const FormatException('Unknown native recording status.'),
    };
  }

  @override
  Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestRecordingPermission') == true;

  @override
  Future<bool> discard(Uri uri) async =>
      await _channel.invokeMethod<bool>('discardRecording', uri.toString()) ==
      true;

  @override
  Future<bool> retainForPreview(Uri uri) async =>
      await _channel.invokeMethod<bool>('retainRecordingForPreview', uri.toString()) == true;

  @override
  Future<bool> releasePreview(Uri uri) async =>
      await _channel.invokeMethod<bool>('releasePreviewRecording', uri.toString()) == true;
}
