import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'english.dart';
import 'leveled_audio.dart';
import 'malayalam.dart';
import 'speaker_namer.dart';
import 'transcript.dart';

/// What the transcriber found so far.
sealed class Piece {
  const Piece(this.progress);

  /// 0 to 1, for the whole recording.
  final double progress;
}

/// Still looking for speech: nothing to save yet.
class Preparing extends Piece {
  const Preparing(super.progress);
}

/// The audio up to [end], and what in it should be heard [again].
class Finished extends Piece {
  const Finished({
    required this.end,
    required double progress,
    this.lines = const [],
    this.again = const [],
  }) : super(progress);

  final Duration end;
  final List<Line> lines;
  final List<Again> again;
}

/// Which of the stretches to hear [again] are Malayalam. The rest were English.
class Judged extends Piece {
  const Judged(this.again, super.progress);

  final List<Again> again;
}

/// Lines for a [stretch] that was heard again. None if nothing better came.
class HeardAgain extends Piece {
  const HeardAgain(this.stretch, this.lines, super.progress);

  final Again stretch;
  final List<Line> lines;
}

/// The transcript so far with the next piece.
Transcript addPiece(Transcript to, Piece piece) => switch (piece) {
  Preparing() => to,
  Finished() => to.extended(piece.end, piece.lines, piece.again),
  Judged() => to.judged(piece.again),
  HeardAgain() => to.improved(piece.stretch, piece.lines),
};

abstract interface class Transcriber {
  /// Transcribes the audio after [from]. Cancelling completes once the memory
  /// is released, which can take a few seconds.
  ///
  /// [voices] maps people to their voice samples. With [strict], only clear
  /// matches are named; use it when someone gave no sample.
  ///
  /// English comes first. Parts that may not be English are given as
  /// [Again], judged by their sound, and transcribed as Malayalam at the end. [waiting] are such
  /// parts from an earlier, interrupted run. [names] count as English words.
  Stream<Piece> transcribe(
    String wavPath, {
    required String modelDir,
    Duration from,
    Map<String, String> voices,
    bool strict,
    List<Again> waiting,
    List<String> names,
  });
}

typedef _Job = ({
  SendPort reply,
  String wav,
  String models,
  Duration from,
  Map<String, String> voices,
  bool strict,
  List<Again> waiting,
  List<String> names,
});

/// Parakeet v2 through sherpa-onnx, then Whisper for Malayalam, in an isolate.
class SherpaTranscriber implements Transcriber {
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
          waiting: waiting,
          names: names,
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

/// Malayalam takes about this many times longer than English.
const _slower = 10;

Future<void> _work(_Job job) async {
  final control = ReceivePort();
  var stopped = false;
  control.listen((_) => stopped = true);
  job.reply.send(control.sendPort);

  final audio = LeveledAudio(job.wav);
  OfflineRecognizer? recognizer;
  MalayalamDetector? detector;
  Malayalam? malayalam;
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
        job.reply.send(Preparing(percent / 100));
      },
    );
    final spans = capSpans(joinSpans(speech, audio.length), audio.quietest);
    final total = spans.fold(0, (sum, s) => sum + s.$2 - s.$1);
    final english = EnglishWords('${job.models}/cmudict.dict', job.names);
    final waiting = [...job.waiting];
    var done = 0;
    var best = 0.0;
    // How much Malayalam there is shows only on the way: assume the rest is
    // like the part already heard. Never goes back.
    double progress() {
      final later = _later(waiting);
      final all = total + (done == 0 ? later : later * total / done);
      final part = all == 0 ? 1.0 : done / all;
      return best = max(best, min(1, _preparing + (1 - _preparing) * part));
    }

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
      final OfflineRecognizerResult result;
      try {
        stream.acceptWaveform(samples: speech, sampleRate: sampleRate);
        recognizer.decode(stream);
        result = recognizer.getResult(stream);
      } finally {
        stream.free();
      }
      final words = wordsFrom(result.tokens, result.timestamps);
      final speakerAt = namer?.name(speech);
      final lines = <Line>[];
      // People switch in the middle, and the Malayalam model hears at most
      // eight seconds at a time.
      final parts = [
        for (final (start, until) in capSpans(
          [(from, to)],
          audio.quietest,
          most: 8,
        ))
          (
            start: _whole(start),
            until: _whole(until),
            words: [
              for (final w in words)
                if (from + w.$1 * sampleRate case final at
                    when at >= start && at < until)
                  w,
            ],
          ),
      ];
      final languages = [
        for (final p in parts)
          english.judge(
            p.words.map((w) => w.$2),
            (p.until - p.start) / sampleRate,
          ),
      ];
      final again = <Again>[];
      // Lines may run on through English parts, but not into the others.
      var run = <Word>[];
      void finish(int until) {
        lines.addAll(
          linesFrom(
            run,
            start: _time(from),
            end: _time(until),
            speakerAt: speakerAt,
          ),
        );
        run = [];
      }

      for (final (i, part) in parts.indexed) {
        final english = languages[i] == Language.english;
        if (!english) finish(part.start);
        run.addAll(part.words);
        if (!english) {
          finish(part.until);
          again.add((
            start: _time(part.start),
            end: _time(part.until),
            sure: languages[i] == Language.other,
          ));
        }
      }
      finish(to);
      waiting.addAll(again);
      job.reply.send(
        Finished(end: end, progress: progress(), lines: lines, again: again),
      );
    }

    // One large model in memory at a time.
    recognizer?.free();
    recognizer = null;
    final before = best;
    if (waiting.any((w) => !w.sure)) {
      final all = _later(waiting);
      final sounds = <Again, double>{};
      var judged = 0;
      detector = MalayalamDetector('${job.models}/languages.bin');
      for (final w in waiting.where((w) => !w.sure)) {
        await Future<void>.delayed(Duration.zero);
        if (stopped) return;
        final (from, to) = (_sample(w.start), _sample(w.end));
        sounds[w] = detector.judge(audio.read(from, to));
        judged += to - from;
        best = before + (1 - before) * judged / all;
        job.reply.send(Preparing(best));
      }
      detector.close();
      detector = null;
      final kept = malayalamIn(waiting, sounds);
      waiting
        ..clear()
        ..addAll(kept);
      job.reply.send(Judged(kept, best));
    }

    final length = _later(waiting);
    final judgedAt = best;
    var heard = 0;
    if (waiting.isNotEmpty) {
      malayalam = Malayalam('${job.models}/malayalam.bin');
    }
    for (final stretch in waiting) {
      await Future<void>.delayed(Duration.zero);
      if (stopped) return;
      final (:start, :end, sure: _) = stretch;
      final speech = audio.read(_sample(start), _sample(end));
      final lines = linesFrom(
        malayalam!.hear(speech),
        start: start,
        end: end,
        speakerAt: namer?.name(speech),
      );
      heard += _later([stretch]);
      job.reply.send(
        HeardAgain(stretch, lines, judgedAt + (1 - judgedAt) * heard / length),
      );
    }
  } finally {
    recognizer?.free();
    detector?.close();
    malayalam?.close();
    namer?.free();
    audio.close();
    control.close();
  }
}

/// How long the second look at these takes, as samples of English.
int _later(List<Again> waiting) => waiting.fold(
  0,
  (sum, w) => sum + (w.sure ? _slower : 1) * _sample(w.end - w.start),
);

/// The stretches that are Malayalam, by how each of the unsure ones [sounds].
/// A weaker sign is enough close to clear Malayalam. See docs/MODELS.md.
List<Again> malayalamIn(List<Again> waiting, Map<Again, double> sounds) {
  const near = Duration(seconds: 30);
  final clear = [
    for (final w in waiting)
      if (w.sure || sounds[w]! > .5) w,
  ];
  return [
    for (final w in waiting)
      if (clear.contains(w) ||
          sounds[w]! > .15 &&
              clear.any(
                (c) => c.start < w.end + near && c.end > w.start - near,
              ))
        (start: w.start, end: w.end, sure: true),
  ];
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

/// As if saved and read again, so an interrupted run gives the same text.
int _whole(int samples) => _sample(_time(samples));

int _sample(Duration time) => time.inMilliseconds * sampleRate ~/ 1000;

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
