import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const sampleRate = 16000;
const _header = 44;

/// Reads parts of a 16 kHz mono WAV with quiet stretches made louder, without
/// loading the whole recording. Same method as tool/bench/bench.py.
class LeveledAudio {
  LeveledAudio(String path) : _file = File(path).openSync() {
    length = max(0, (_file.lengthSync() - _header) ~/ 2);
    final loudness = <double>[];
    for (var at = 0; at < length; at += sampleRate) {
      final block = _raw(at, min(at + sampleRate, length));
      var sum = 0.0;
      for (final v in block) {
        sum += (v / 32768) * (v / 32768);
      }
      loudness.add(sqrt(sum / block.length + 1e-10));
    }
    for (var i = 0; i < loudness.length; i++) {
      final near = loudness.sublist(max(0, i - 2), min(loudness.length, i + 3));
      // Near-silence is lifted at most 20 times.
      _gain.add(min(.08 / near.reduce(max), 20));
    }
  }

  final RandomAccessFile _file;
  final _gain = <double>[];

  /// In samples.
  late final int length;

  Int16List _raw(int from, int to) {
    _file.setPositionSync(_header + from * 2);
    final bytes = _file.readSync((to - from) * 2);
    return Int16List.sublistView(bytes, 0, bytes.length ~/ 2 * 2);
  }

  Float32List read(int from, int to) {
    final raw = _raw(from, to);
    final out = Float32List(raw.length);
    for (var i = 0; i < raw.length; i++) {
      // Between the middles of two seconds, blend their gains.
      final x = (from + i) / sampleRate - .5;
      final a = x.floor().clamp(0, _gain.length - 1);
      final b = min(a + 1, _gain.length - 1);
      final gain = _gain[a] + (_gain[b] - _gain[a]) * (x - a).clamp(0, 1);
      out[i] = (raw[i] / 32768 * gain).clamp(-1, 1);
    }
    return out;
  }

  /// The middle of the quietest fifth of a second between two points.
  int quietest(int from, int to) {
    const step = sampleRate ~/ 20, width = 4;
    final raw = _raw(from, to);
    final energy = [
      for (var at = 0; at + step <= raw.length; at += step)
        raw.skip(at).take(step).fold(0.0, (sum, v) => sum + v * v),
    ];
    var best = 0;
    var least = double.infinity;
    for (var i = 0; i + width <= energy.length; i++) {
      final sum = energy.skip(i).take(width).fold(0.0, (a, b) => a + b);
      if (sum < least) (best, least) = (i, sum);
    }
    return from + (best + width ~/ 2) * step;
  }

  void close() => _file.closeSync();
}

/// Widens each stretch of speech by a third of a second and joins those less
/// than a second apart, up to 25 seconds. Cuts lose words at the edges.
List<(int, int)> joinSpans(List<(int, int)> spans, int length) {
  final joined = <(int, int)>[];
  for (final (from, to) in spans) {
    final start = max(0, from - sampleRate ~/ 3);
    final end = min(length, to + sampleRate ~/ 3);
    if (joined.isEmpty) {
      joined.add((start, end));
      continue;
    }
    final last = joined.last;
    if (start - last.$2 < sampleRate && end - last.$1 < 25 * sampleRate) {
      joined.last = (last.$1, end);
    } else {
      joined.add((max(start, last.$2), end));
    }
  }
  return joined;
}

/// Cuts stretches longer than [most] seconds where it is [quietest]. The speech
/// model's memory grows with the length of what it hears: two minutes without
/// a pause need 3.5 GB, and Android then ends the app. See docs/MODELS.md.
List<(int, int)> capSpans(
  List<(int, int)> spans,
  int Function(int from, int to) quietest, {
  int most = 25,
}) {
  final longest = most * sampleRate;
  final capped = <(int, int)>[];
  for (var (from, to) in spans) {
    while (to - from > longest) {
      // Leaves at least a fifth of the longest for the last part.
      final latest = min(from + longest, to - longest ~/ 5);
      final cut = quietest(latest - longest * 2 ~/ 5, latest);
      capped.add((from, cut));
      from = cut;
    }
    capped.add((from, to));
  }
  return capped;
}
