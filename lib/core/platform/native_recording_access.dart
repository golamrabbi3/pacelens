import 'package:flutter/services.dart';

abstract interface class NativeRecordingAccess {
  Future<bool> requestPermission();
  Future<bool> discard(Uri uri);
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
}
