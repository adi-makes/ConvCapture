import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'leveled_audio.dart';
import 'speaker_namer.dart';
import 'transcript.dart';

/// A finished stretch of audio.
class Piece {
  const Piece({
    required Duration this.end,
    required this.progress,
    this.lines = const [],
  });

  /// Still looking for speech: nothing to save yet.
  const Piece.preparing(this.progress) : end = null, lines = const [];

  final Duration? end;

  /// 0 to 1, for the whole recording.
  final double progress;
  final List<Line> lines;
}

abstract interface class Transcriber {
  /// Transcribes the audio after [from]. Cancelling completes once the memory
  /// is released, which can take a few seconds.
  ///
  /// [voices] maps people to their voice samples. With [strict], only clear
  /// matches are named; use it when someone gave no sample.
  Stream<Piece> transcribe(
    String wavPath, {
    required String modelDir,
    Duration from,
    Map<String, String> voices,
    bool strict,
  });
}

typedef _Job = ({
  SendPort reply,
  String wav,
  String models,
  Duration from,
  Map<String, String> voices,
  bool strict,
});

/// Parakeet v2 through sherpa-onnx, in its own isolate.
class SherpaTranscriber implements Transcriber {
  @override
  Stream<Piece> transcribe(
    String wavPath, {
    required String modelDir,
    Duration from = Duration.zero,
    Map<String, String> voices = const {},
    bool strict = false,
  }) {
    final port = ReceivePort();
    final exited = Completer<void>();
    late final StreamController<Piece> events;
    SendPort? stop;
    var cancelled = false;

    port.listen((message) {
      switch (message) {
        case final SendPort p:
          stop = p;
          if (cancelled) p.send(null);
        case final Piece p:
          if (!cancelled) events.add(p);
        case [final String error, _]:
          if (!cancelled) events.addError(StateError(error));
        case null: // The isolate has ended.
          port.close();
          exited.complete();
          if (!cancelled) events.close();
      }
    });
    events = StreamController<Piece>(
      onListen: () => Isolate.spawn(
        _work,
        (
          reply: port.sendPort,
          wav: wavPath,
          models: modelDir,
          from: from,
          voices: voices,
          strict: strict,
        ),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'transcriber',
      ),
      onCancel: () {
        cancelled = true;
        stop?.send(null);
        return exited.future;
      },
    );
    return events.stream;
  }
}

/// Finding speech takes about this much of the whole job.
const _preparing = .2;

Future<void> _work(_Job job) async {
  final control = ReceivePort();
  var stopped = false;
  control.listen((_) => stopped = true);
  job.reply.send(control.sendPort);

  final audio = LeveledAudio(job.wav);
  OfflineRecognizer? recognizer;
  SpeakerNamer? namer;
  try {
    initBindings();
    if (job.voices.isNotEmpty) namer = _namer(job);
    var shown = 0;
    final speech = _findSpeech(
      audio,
      job.models,
      onProgress: (part) {
        final percent = (part * _preparing * 100).floor();
        if (percent == shown) return;
        shown = percent;
        job.reply.send(Piece.preparing(percent / 100));
      },
    );
    final spans = capSpans(joinSpans(speech, audio.length), audio.quietest);
    final total = spans.fold(0, (sum, s) => sum + s.$2 - s.$1);
    var done = 0;
    for (final (from, to) in spans) {
      // Lets a stop request in between pieces.
      await Future<void>.delayed(Duration.zero);
      if (stopped) return;
      final end = _time(to);
      done += to - from;
      if (end <= job.from) continue;
      // Loaded only now, after speech detection has released its memory.
      recognizer ??= _recognizer(job.models);
      final speech = audio.read(from, to);
      final stream = recognizer.createStream();
      try {
        stream.acceptWaveform(samples: speech, sampleRate: sampleRate);
        recognizer.decode(stream);
        final result = recognizer.getResult(stream);
        job.reply.send(
          Piece(
            end: end,
            progress: _preparing + (1 - _preparing) * done / total,
            lines: linesFrom(
              result.tokens,
              result.timestamps,
              start: _time(from),
              end: end,
              speakerAt: namer?.name(speech),
            ),
          ),
        );
      } finally {
        stream.free();
      }
    }
  } finally {
    recognizer?.free();
    namer?.free();
    audio.close();
    control.close();
  }
}

SpeakerNamer _namer(_Job job) {
  final namer = SpeakerNamer(job.models, strict: job.strict);
  for (final MapEntry(key: person, value: path) in job.voices.entries) {
    // A lost sample must not cost anyone the transcript.
    if (!File(path).existsSync()) continue;
    final sample = LeveledAudio(path);
    try {
      // Only the speech: silence would blur the voice.
      final speech = [
        for (final (from, to) in _findSpeech(sample, job.models))
          ...sample.read(from, min(to, sample.length)),
      ];
      if (speech.length >= sampleRate) {
        namer.addVoice(person, Float32List.fromList(speech));
      }
    } finally {
      sample.close();
    }
  }
  return namer;
}

/// Whole milliseconds, as saved. Finer values would not equal the saved resume
/// point, and the last piece would be written twice.
Duration _time(int samples) =>
    Duration(milliseconds: samples * 1000 ~/ sampleRate);

/// Settings match tool/bench/bench.py; see docs/MODELS.md before changing them.
List<(int, int)> _findSpeech(
  LeveledAudio audio,
  String models, {
  void Function(double part)? onProgress,
}) {
  final vad = VoiceActivityDetector(
    config: VadModelConfig(
      sileroVad: SileroVadModelConfig(
        model: '$models/silero_vad.onnx',
        threshold: .3,
        minSilenceDuration: .4,
        maxSpeechDuration: 20,
      ),
      debug: false,
    ),
    bufferSizeInSeconds: 60,
  );
  final spans = <(int, int)>[];
  var interrupted = false;
  void drain() {
    while (!vad.isEmpty()) {
      final speech = vad.front();
      final end = speech.start + speech.samples.length;
      if (interrupted && speech.start - spans.last.$2 < sampleRate) {
        spans.last = (spans.last.$1, end); // The same stretch goes on.
      } else {
        spans.add((speech.start, end));
      }
      interrupted = false;
      vad.pop();
    }
  }

  const window = 512;
  const block = window * 250;
  // The detector's own limit does not hold when nobody pauses, and it slows
  // down with the length of a stretch: minutes of it take minutes.
  const most = 25 * sampleRate;
  var unbroken = 0;
  try {
    for (var at = 0; at < audio.length; at += block) {
      final end = at + block < audio.length ? at + block : audio.length;
      final samples = audio.read(at, end);
      for (var i = 0; i < samples.length; i += window) {
        final to = i + window < samples.length ? i + window : samples.length;
        vad.acceptWaveform(Float32List.sublistView(samples, i, to));
        drain();
        unbroken = vad.isDetected() ? unbroken + window : 0;
        if (unbroken >= most) {
          vad.flush();
          drain();
          interrupted = spans.isNotEmpty;
          unbroken = 0;
        }
      }
      onProgress?.call(end / audio.length);
    }
    vad.flush();
    drain();
  } finally {
    vad.free();
  }
  return spans;
}

OfflineRecognizer _recognizer(String models) => OfflineRecognizer(
  OfflineRecognizerConfig(
    model: OfflineModelConfig(
      transducer: OfflineTransducerModelConfig(
        encoder: '$models/encoder.int8.onnx',
        decoder: '$models/decoder.int8.onnx',
        joiner: '$models/joiner.int8.onnx',
      ),
      tokens: '$models/tokens.txt',
      modelType: 'nemo_transducer',
      numThreads: 4,
      debug: false,
    ),
  ),
);
