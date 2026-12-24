import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'leveled_audio.dart';
import 'transcript.dart';

/// A finished stretch of audio.
class Piece {
  const Piece({
    required this.end,
    required this.progress,
    this.lines = const [],
  });
  final Duration end;

  /// 0 to 1, for the whole recording.
  final double progress;
  final List<Line> lines;
}

abstract interface class Transcriber {
  /// Transcribes the audio after [from]. Cancelling completes once the memory
  /// is released, which can take a few seconds.
  Stream<Piece> transcribe(
    String wavPath, {
    required String modelDir,
    Duration from,
  });
}

typedef _Job = ({SendPort reply, String wav, String models, Duration from});

/// Parakeet v2 through sherpa-onnx, in its own isolate.
class SherpaTranscriber implements Transcriber {
  @override
  Stream<Piece> transcribe(
    String wavPath, {
    required String modelDir,
    Duration from = Duration.zero,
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
        (reply: port.sendPort, wav: wavPath, models: modelDir, from: from),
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

Future<void> _work(_Job job) async {
  final control = ReceivePort();
  var stopped = false;
  control.listen((_) => stopped = true);
  job.reply.send(control.sendPort);

  final audio = LeveledAudio(job.wav);
  OfflineRecognizer? recognizer;
  try {
    initBindings();
    final spans = joinSpans(_findSpeech(audio, job.models), audio.length);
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
      final stream = recognizer.createStream();
      try {
        stream.acceptWaveform(
          samples: audio.read(from, to),
          sampleRate: sampleRate,
        );
        recognizer.decode(stream);
        final result = recognizer.getResult(stream);
        job.reply.send(
          Piece(
            end: end,
            progress: done / total,
            lines: linesFrom(
              result.tokens,
              result.timestamps,
              start: _time(from),
              end: end,
            ),
          ),
        );
      } finally {
        stream.free();
      }
    }
  } finally {
    recognizer?.free();
    audio.close();
    control.close();
  }
}

/// Whole milliseconds, as saved. Finer values would not equal the saved resume
/// point, and the last piece would be written twice.
Duration _time(int samples) =>
    Duration(milliseconds: samples * 1000 ~/ sampleRate);

/// Settings match tool/bench/bench.py; see docs/MODELS.md before changing them.
List<(int, int)> _findSpeech(LeveledAudio audio, String models) {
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
  void drain() {
    while (!vad.isEmpty()) {
      final speech = vad.front();
      spans.add((speech.start, speech.start + speech.samples.length));
      vad.pop();
    }
  }

  const window = 512;
  const block = window * 250;
  try {
    for (var at = 0; at < audio.length; at += block) {
      final end = at + block < audio.length ? at + block : audio.length;
      final samples = audio.read(at, end);
      for (var i = 0; i < samples.length; i += window) {
        final to = i + window < samples.length ? i + window : samples.length;
        vad.acceptWaveform(Float32List.sublistView(samples, i, to));
        drain();
      }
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
