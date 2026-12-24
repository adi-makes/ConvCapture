import 'package:flutter/services.dart';

import '../audio/recorder.dart';

/// What transcription needs from Android.
abstract interface class SpeechHost {
  /// The folder with the speech models. The first call unpacks them, which
  /// takes a while. Throws [RecorderException] with `storage` or `models`.
  Future<String> modelDir();

  /// Keeps the phone working and shows progress. Null means finished.
  Future<void> working(double? progress);

  /// Opens Android's share sheet for a file made by `SessionStore.export`.
  Future<void> share(String path, String mimeType);
}

class NativeSpeechHost implements SpeechHost {
  static const _channel = MethodChannel('convocapture/recorder');

  @override
  Future<String> modelDir() async {
    try {
      return (await _channel.invokeMethod<String>('modelDir'))!;
    } on PlatformException catch (e) {
      throw RecorderException(e.code);
    }
  }

  @override
  Future<void> working(double? progress) => _channel.invokeMethod<void>(
    'working',
    progress == null ? null : (progress * 100).round(),
  );

  @override
  Future<void> share(String path, String mimeType) =>
      _channel.invokeMethod<void>('share', {'path': path, 'type': mimeType});
}
