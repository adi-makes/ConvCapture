import 'dart:io';
import 'dart:typed_data';

import 'package:convocapture/core/speech/leveled_audio.dart';
import 'package:convocapture/core/speech/transcript.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('words are grouped into lines at pauses', () {
    final lines = linesFrom(
      [' Hel', 'lo', ' there', '.', ' We', ' can', '.', ' Yes', '.', ' No'],
      [0, .1, .3, .5, 1.5, 1.7, 1.8, 1.9, 2.1, 5],
      start: const Duration(seconds: 10),
      end: const Duration(seconds: 16),
    );
    expect(lines.map((l) => l.text), ['Hello there.', 'We can. Yes.', 'No']);
    expect(lines[1].start, const Duration(milliseconds: 11500));
    expect(lines.last.end, const Duration(seconds: 16));
  });

  test('nothing heard gives no lines', () {
    expect(
      linesFrom([], [], start: Duration.zero, end: const Duration(seconds: 1)),
      isEmpty,
    );
  });

  test('speech is widened and joined, but not past 25 seconds', () {
    const s = sampleRate;
    expect(joinSpans([(s, 2 * s), (3 * s, 4 * s), (20 * s, 21 * s)], 60 * s), [
      (s - s ~/ 3, 4 * s + s ~/ 3),
      (20 * s - s ~/ 3, 21 * s + s ~/ 3),
    ]);
    final long = joinSpans([(0, 20 * s), (20 * s + 10, 30 * s)], 30 * s);
    expect(long, hasLength(2));
    expect(long.last.$1, long.first.$2, reason: 'nothing is read twice');
  });

  test('quiet speech is made louder, and any part can be read', () {
    final file = File('${Directory.systemTemp.createTempSync().path}/a.wav');
    addTearDown(() => file.parent.deleteSync(recursive: true));
    final samples = Int16List(sampleRate * 3 + 100)
      ..fillRange(0, sampleRate * 3 + 100, 328);
    file.writeAsBytesSync([...Uint8List(44), ...samples.buffer.asUint8List()]);
    final audio = LeveledAudio(file.path);
    addTearDown(audio.close);
    expect(audio.length, samples.length);
    expect(audio.read(1000, 1010), everyElement(closeTo(.08, .001)));
    expect(audio.read(audio.length - 5, audio.length), hasLength(5));
  });
}
