import 'package:flutter/services.dart';

class RecorderStatus {
  const RecorderStatus({
    this.active = false,
    this.recording = false,
    this.elapsed = Duration.zero,
    this.level = 0,
    this.reason,
    this.sessionId,
  });

  /// A recording exists, running or paused.
  final bool active;
  final bool recording;

  /// Length of the recorded audio. Pauses are not in the file.
  final Duration elapsed;

  /// Loudness from 0 to 1.
  final double level;

  /// Why it paused by itself: `interrupted`, `storage` or `failed`.
  final String? reason;
  final String? sessionId;
}

enum Permission { granted, denied, blocked }

/// Thrown when the microphone could not start. [reason] is `permission`,
/// `storage`, `busy` or `failed`.
class RecorderException implements Exception {
  const RecorderException(this.reason);
  final String reason;
  @override
  String toString() => 'RecorderException($reason)';
}

abstract interface class Recorder {
  Future<Permission> askMicrophone();
  Future<void> askNotifications();
  Future<void> openSettings();
  Future<void> keepScreenOn(bool on);

  Future<void> startSample(String path);
  Future<void> stopSample();
  Stream<RecorderStatus> get sample;

  Future<void> start(String sessionId, String path);
  Future<void> pause();
  Future<RecorderStatus> resume();

  /// Returns the length, or null if nothing was being recorded.
  Future<Duration?> stop();
  Future<RecorderStatus> status();
  Stream<RecorderStatus> get recording;
}

/// Talks to MainActivity.kt.
class NativeRecorder implements Recorder {
  static const _channel = MethodChannel('convocapture/recorder');

  static Future<String> filesDir() async =>
      (await _channel.invokeMethod<String>('filesDir'))!;

  @override
  final Stream<RecorderStatus> recording = const EventChannel(
    'convocapture/recording',
  ).receiveBroadcastStream().map(_read);

  @override
  final Stream<RecorderStatus> sample = const EventChannel(
    'convocapture/sample',
  ).receiveBroadcastStream().map(_read);

  static RecorderStatus _read(Object? event) {
    final m = event! as Map<Object?, Object?>;
    return RecorderStatus(
      active: m['active']! as bool,
      recording: m['recording']! as bool,
      elapsed: Duration(milliseconds: m['ms']! as int),
      level: m['level']! as double,
      reason: m['reason'] as String?,
      sessionId: m['id'] as String?,
    );
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw RecorderException(e.code);
    }
  }

  @override
  Future<Permission> askMicrophone() async =>
      Permission.values.byName((await _call<String>('askMicrophone'))!);
  @override
  Future<void> askNotifications() => _call<String>('askNotifications');
  @override
  Future<void> openSettings() => _call<void>('openSettings');
  @override
  Future<void> keepScreenOn(bool on) => _call<void>('keepScreenOn', on);
  @override
  Future<void> startSample(String path) => _call<void>('sampleStart', path);
  @override
  Future<void> stopSample() => _call<void>('sampleStop');
  @override
  Future<void> start(String sessionId, String path) =>
      _call<void>('start', {'id': sessionId, 'path': path});
  @override
  Future<void> pause() => _call<Object>('pause');
  @override
  Future<RecorderStatus> resume() async => _read(await _call<Object>('resume'));
  @override
  Future<RecorderStatus> status() async => _read(await _call<Object>('status'));
  @override
  Future<Duration?> stop() async {
    final ms = await _call<int>('stop');
    return ms == null ? null : Duration(milliseconds: ms);
  }
}
