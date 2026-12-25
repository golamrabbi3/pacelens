import 'package:flutter/services.dart';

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
