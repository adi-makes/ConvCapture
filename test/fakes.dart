import 'dart:async';
import 'dart:io';

import 'package:convocapture/core/audio/recorder.dart';

/// Records which microphone calls were made, and writes a small WAV body.
class FakeRecorder implements Recorder {
  final calls = <String>[];
  final sampleEvents = StreamController<RecorderStatus>.broadcast();
  final recordingEvents = StreamController<RecorderStatus>.broadcast();
  Permission permission = Permission.granted;
  String? startError;
  RecorderStatus current = const RecorderStatus();

  void _write(String path) => File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(44 + 32000, 0));

  @override
  Future<Permission> askMicrophone() async => permission;
  @override
  Future<void> askNotifications() async {}
  @override
  Future<void> openSettings() async => calls.add('openSettings');
  @override
  Future<void> keepScreenOn(bool on) async {}
  @override
  Future<void> startSample(String path) async {
    calls.add('startSample');
    _write(path);
  }

  @override
  Future<void> stopSample() async => calls.add('stopSample');
  @override
  Stream<RecorderStatus> get sample => sampleEvents.stream;
  @override
  Future<void> start(String sessionId, String path) async {
    if (startError != null) throw RecorderException(startError!);
    calls.add('start');
    _write(path);
    current = RecorderStatus(
      active: true,
      recording: true,
      sessionId: sessionId,
    );
  }

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<RecorderStatus> resume() async {
    calls.add('resume');
    return current;
  }

  @override
  Future<Duration?> stop() async {
    calls.add('stop');
    final was = current.active;
    current = const RecorderStatus();
    return was ? const Duration(seconds: 1) : null;
  }

  @override
  Future<RecorderStatus> status() async => current;
  @override
  Stream<RecorderStatus> get recording => recordingEvents.stream;
}
