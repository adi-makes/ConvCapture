import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'leveled_audio.dart' show sampleRate;

/// What has been heard so far of someone reading a sentence aloud.
class Heard {
  const Heard({required this.speech, required this.words});

  /// Real speech only: noise and silence do not count.
  final Duration speech;

  /// How many words of the sentence have been read.
  final int words;
}

abstract interface class SentenceFollower {
  /// Follows [words] in a WAV file while it is still being recorded. Ends when
  /// the listener cancels.
  Stream<Heard> follow(
    String wavPath, {
    required String modelDir,
    required List<String> words,
  });
}

/// How many words of [sentence] are covered by [heard], which may contain
/// mistakes. Skips a few words at a time, because names are often misheard.
int wordsRead(String heard, List<String> sentence) {
  final script = sentence.map(_plain).toList();
  var read = 0;
  for (final word in heard.split(' ').map(_plain)) {
    if (word.isEmpty) continue;
    final long = word.length > 3;
    final last = min(script.length, read + (long ? 5 : 3));
    for (var i = read; i < last; i++) {
      if (_alike(word, script[i]) >= (long ? .7 : .75)) {
        read = i + 1;
        break;
      }
    }
  }
  return read;
}

String _plain(String word) =>
    word.toLowerCase().replaceAll(RegExp('[^a-z]'), '');

/// 1 for the same word, 0 for nothing in common (edit distance).
double _alike(String a, String b) {
  var row = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final next = [i];
    for (var j = 1; j <= b.length; j++) {
      final swap = row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      next.add(min(swap, min(row[j], next[j - 1]) + 1));
    }
    row = next;
  }
  return 1 - row.last / max(1, max(a.length, b.length));
}

typedef _Job = ({
  SendPort reply,
  String wav,
  String models,
  List<String> words,
});

/// A small streaming model (5 MB) for the words and Silero for the speech, in
/// their own isolate. Reads the file as the recorder writes it.
class SherpaFollower implements SentenceFollower {
  @override
  Stream<Heard> follow(
    String wavPath, {
    required String modelDir,
    required List<String> words,
  }) {
    final port = ReceivePort();
    SendPort? stop;
    var cancelled = false;
    late final StreamController<Heard> events;
    port.listen((message) {
      switch (message) {
        case final SendPort p:
          stop = p;
          if (cancelled) p.send(null);
        case final Heard h:
          if (!cancelled) events.add(h);
        case [final String error, _]:
          if (!cancelled) events.addError(StateError(error));
        case null: // The isolate has ended.
          port.close();
          if (!cancelled) events.close();
      }
    });
    return (events = StreamController<Heard>(
      onListen: () => Isolate.spawn(
        _follow,
        (reply: port.sendPort, wav: wavPath, models: modelDir, words: words),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'follower',
      ),
      onCancel: () {
        cancelled = true;
        stop?.send(null);
      },
    )).stream;
  }
}

Future<void> _follow(_Job job) async {
  final control = ReceivePort();
  var stopped = false;
  control.listen((_) => stopped = true);
  job.reply.send(control.sendPort);

  initBindings();
  final models = job.models;
  final recognizer = OnlineRecognizer(
    OnlineRecognizerConfig(
      model: OnlineModelConfig(
        transducer: OnlineTransducerModelConfig(
          encoder: '$models/follow-encoder.int8.onnx',
          decoder: '$models/follow-decoder.onnx',
          joiner: '$models/follow-joiner.int8.onnx',
        ),
        tokens: '$models/follow-tokens.txt',
        numThreads: 1,
        debug: false,
      ),
      enableEndpoint: false,
    ),
  );
  final stream = recognizer.createStream();
  final vad = VoiceActivityDetector(
    config: VadModelConfig(
      sileroVad: SileroVadModelConfig(model: '$models/silero_vad.onnx'),
      debug: false,
    ),
    bufferSizeInSeconds: 30,
  );
  final file = File(job.wav).openSync();
  try {
    const window = 512;
    var at = 44; // After the WAV header.
    var speech = 0;
    var read = 0;
    var loudest = 0.0;
    while (!stopped) {
      final ready = (file.lengthSync() - at) ~/ (window * 2) * window * 2;
      if (ready <= 0) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }
      file.setPositionSync(at);
      final raw = Int16List.sublistView(file.readSync(ready));
      at += ready;
      for (var i = 0; i < raw.length; i += window) {
        final samples = Float32List(window);
        for (var j = 0; j < window; j++) {
          samples[j] = raw[i + j] / 32768;
        }
        // Phones record quietly. Bring the voice up to a normal level, judged
        // by the loudest moment of the last few seconds.
        final power = samples.fold(0.0, (sum, v) => sum + v * v) / window;
        loudest = max(sqrt(power), loudest * .995);
        final gain = min(.12 / max(loudest, 1e-5), 12.0);
        for (var j = 0; j < window; j++) {
          samples[j] = (samples[j] * gain).clamp(-1, 1);
        }
        vad.acceptWaveform(samples);
        if (vad.isDetected()) speech += window;
        while (!vad.isEmpty()) {
          vad.pop();
        }
        stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
      }
      while (recognizer.isReady(stream)) {
        recognizer.decode(stream);
      }
      read = max(read, wordsRead(recognizer.getResult(stream).text, job.words));
      job.reply.send(
        Heard(
          speech: Duration(milliseconds: speech * 1000 ~/ sampleRate),
          words: read,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
  } finally {
    file.closeSync();
    vad.free();
    stream.free();
    recognizer.free();
    control.close();
  }
}
