import 'dart:async';
import 'dart:io';

import 'package:convocapture/core/audio/player.dart';
import 'package:convocapture/core/audio/recorder.dart';
import 'package:convocapture/core/speech/sentence_follower.dart';
import 'package:convocapture/core/speech/speech_host.dart';
import 'package:convocapture/core/speech/transcriber.dart';
import 'package:convocapture/core/speech/transcript.dart';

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

/// Emits only what the test tells it to.
class FakeTranscriber implements Transcriber {
  StreamController<Piece>? _events;
  String? path;
  Duration? from;
  Map<String, String> voices = const {};
  bool? strict;
  List<Again> waiting = const [];
  Duration _at = Duration.zero;
  bool get running => _events != null;

  @override
  Stream<Piece> transcribe(
    String wavPath, {
    required String modelDir,
    Duration from = Duration.zero,
    Map<String, String> voices = const {},
    bool strict = false,
    List<Again> waiting = const [],
    List<String> names = const [],
  }) {
    this.waiting = waiting;
    path = wavPath;
    this.voices = voices;
    this.strict = strict;
    this.from = _at = from;
    return (_events = StreamController<Piece>(
      onCancel: () => _events = null,
    )).stream;
  }

  void piece(
    int endSeconds,
    String text, {
    double progress = 1,
    String? speaker,
    bool again = false,
  }) {
    final end = Duration(seconds: endSeconds);
    _events!.add(
      Finished(
        end: end,
        progress: progress,
        again: [if (again) (start: _at, end: end, sure: true)],
        lines: [Line(start: _at, end: end, text: text, speaker: speaker)],
      ),
    );
    _at = end;
  }

  void hearAgain(Again stretch, List<String> texts) => _events!.add(
    HeardAgain(stretch, [
      for (final t in texts)
        Line(start: stretch.start, end: stretch.end, text: t),
    ], 1),
  );

  void finish() => _events!.close();
  void fail() => _events!.addError(StateError('model'));
}

/// Hears only what the test tells it to.
class FakeFollower implements SentenceFollower {
  StreamController<Heard>? _events;
  List<String> words = const [];

  @override
  Stream<Heard> follow(
    String wavPath, {
    required String modelDir,
    required List<String> words,
  }) {
    this.words = words;
    return (_events = StreamController<Heard>()).stream;
  }

  void hear(int ms, int words) => _events!.add(
    Heard(
      speech: Duration(milliseconds: ms),
      words: words,
    ),
  );
}

class FakeSpeechHost implements SpeechHost {
  String? shared;
  @override
  Future<void> share(String path, String mimeType) async => shared = path;
  @override
  Future<String> modelDir() async => 'models';
  @override
  Future<void> working(double? progress) async {}
}

class FakePlayer implements Player {
  Duration? playedFrom;
  Duration? movedTo;
  @override
  Future<void> seek(String path, Duration at) async => movedTo = at;
  @override
  Future<bool> play(String path, Duration from) async {
    playedFrom = from;
    return true;
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> close() async {}
  @override
  Stream<Playback> get playback => const Stream.empty();
}
