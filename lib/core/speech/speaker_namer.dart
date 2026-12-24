import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'leveled_audio.dart';

/// Weakest match that still counts when everyone gave a voice sample.
const _limit = .1;

/// When someone did not, their lines would otherwise go to somebody else.
const _strictLimit = .3;

/// Extra evidence needed to believe the speaker changed.
const _changeCost = .1;

/// Names each second of speech by comparing it with people's voice samples.
/// Measured in tool/bench/speakers.py; see docs/MODELS.md.
class SpeakerNamer {
  SpeakerNamer(String modelDir, {required bool strict})
    : _limitUsed = strict ? _strictLimit : _limit,
      _model = SpeakerEmbeddingExtractor(
        config: SpeakerEmbeddingExtractorConfig(
          model: '$modelDir/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx',
          numThreads: 4,
          debug: false,
        ),
      );

  final SpeakerEmbeddingExtractor _model;
  final double _limitUsed;
  final _voices = <String, Float32List>{};

  void addVoice(String person, Float32List speech) =>
      _voices[person] = _print(speech);

  /// Gives a function from seconds into [speech] to a person, or null.
  String? Function(double) name(Float32List speech) {
    if (_voices.isEmpty) return (_) => null;
    final people = _voices.keys.toList();
    final scores = <List<double>>[];
    const window = 2 * sampleRate;
    var at = 0;
    do {
      final voice = _print(
        Float32List.sublistView(speech, at, min(at + window, speech.length)),
      );
      scores.add([for (final p in people) _similarity(_voices[p]!, voice)]);
      at += sampleRate;
    } while (at + window <= speech.length);
    final path = steadyPath(scores, _limitUsed);
    return (seconds) {
      // Window n covers seconds n to n + 2, so its middle is n + 1.
      final person = path[(seconds - 1).round().clamp(0, path.length - 1)];
      return person == null ? null : people[person];
    };
  }

  Float32List _print(Float32List speech) {
    final stream = _model.createStream();
    try {
      stream.acceptWaveform(samples: speech, sampleRate: sampleRate);
      stream.inputFinished();
      final print = _model.compute(stream);
      final length = sqrt(print.fold(0.0, (sum, v) => sum + v * v));
      for (var i = 0; i < print.length; i++) {
        print[i] /= length;
      }
      return print;
    } finally {
      stream.free();
    }
  }

  static double _similarity(Float32List a, Float32List b) {
    var sum = 0.0;
    for (var i = 0; i < a.length; i++) {
      sum += a[i] * b[i];
    }
    return sum;
  }

  void free() => _model.free();
}

/// The likeliest person at each step, preferring not to change. Null when
/// nobody reaches [limit].
List<int?> steadyPath(List<List<double>> scores, double limit) {
  if (scores.isEmpty) return const [];
  final options = scores.first.length + 1; // The last one means "unknown".
  double score(int step, int option) =>
      option < options - 1 ? scores[step][option] : limit;
  int bestOf(List<double> values) => values.indexOf(values.reduce(max));

  var best = [for (var o = 0; o < options; o++) score(0, o)];
  final from = <List<int>>[];
  for (var step = 1; step < scores.length; step++) {
    final top = bestOf(best);
    final previous = [
      for (var o = 0; o < options; o++)
        best[o] >= best[top] - _changeCost ? o : top,
    ];
    best = [
      for (var o = 0; o < options; o++)
        (previous[o] == o ? best[o] : best[top] - _changeCost) + score(step, o),
    ];
    from.add(previous);
  }
  var option = bestOf(best);
  final path = [option];
  for (final previous in from.reversed) {
    path.add(option = previous[option]);
  }
  return [for (final o in path.reversed) o == options - 1 ? null : o];
}
