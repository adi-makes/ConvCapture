import 'dart:io';
import 'dart:typed_data';

import 'package:convocapture/core/speech/english.dart';
import 'package:convocapture/core/speech/leveled_audio.dart';
import 'package:convocapture/core/speech/malayalam.dart';
import 'package:convocapture/core/speech/sentence_follower.dart';
import 'package:convocapture/core/speech/speaker_namer.dart';
import 'package:convocapture/core/speech/transcriber.dart';
import 'package:convocapture/core/speech/transcript.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('words are grouped into lines at pauses', () {
    final lines = linesFrom(
      wordsFrom(
        [' Hel', 'lo', ' there', '.', ' We', ' can', '.', ' Yes', '.', ' No'],
        [0, .1, .3, .5, 1.5, 1.7, 1.8, 1.9, 2.1, 5],
      ),
      start: const Duration(seconds: 10),
      end: const Duration(seconds: 16),
    );
    expect(lines.map((l) => l.text), ['Hello there.', 'We can. Yes.', 'No']);
    expect(lines[1].start, const Duration(milliseconds: 11500));
    expect(lines.last.end, const Duration(seconds: 16));
  });

  test('a change of speaker starts a new line, decided phrase by phrase', () {
    final lines = linesFrom(
      wordsFrom(
        [
          ' Shall',
          ' we',
          ' start',
          '?',
          ' Yes',
          '.',
          ' I',
          ' am',
          ' ready',
          '.',
        ],
        [0, .3, .6, .8, 1.0, 1.1, 1.3, 1.5, 1.8, 2.0],
      ),
      start: Duration.zero,
      end: const Duration(seconds: 3),
      // One stray word inside the first question is outvoted.
      speakerAt: (s) => s == .3 || s >= 1 ? 'b' : 'a',
    );
    expect(lines.map((l) => (l.speaker, l.text)), [
      ('a', 'Shall we start?'),
      ('b', 'Yes. I am ready.'),
    ]);
  });

  test('a brief better match does not change the speaker', () {
    expect(
      steadyPath([
        [.6, .1],
        [.6, .1],
        [.4, .45],
        [.6, .1],
        [.1, .6],
        [.1, .6],
      ], .1),
      [0, 0, 0, 0, 1, 1],
    );
    expect(
      steadyPath([
        [.05, 0],
        [.02, .01],
      ], .3),
      [null, null],
    );
    expect(steadyPath([], .1), isEmpty);
  });

  test('nothing heard gives no lines', () {
    expect(
      linesFrom([], start: Duration.zero, end: const Duration(seconds: 1)),
      isEmpty,
    );
  });

  test('non-stop speech is cut at quiet moments, never over 25 seconds', () {
    const s = sampleRate;
    final parts = capSpans([
      (0, 10 * s),
      (20 * s, 306 * s),
    ], (from, to) => (from + to) ~/ 2);
    expect(parts.first, (0, 10 * s));
    expect(parts[1].$1, 20 * s);
    expect(parts.last.$2, 306 * s);
    for (final (i, (from, to)) in parts.indexed) {
      expect(to - from, inInclusiveRange(5 * s, 25 * s));
      if (i > 1) expect(from, parts[i - 1].$2, reason: 'nothing is lost');
    }
  });

  test('a read sentence is followed despite misheard names', () {
    final script =
        "I'm Anjali. I agree to this conversation being recorded and turned "
                'into text.'
            .split(' ');
    int read(String heard) => wordsRead(heard, script);
    expect(read(''), 0);
    expect(read("I'M ON JULIE"), lessThan(3));
    expect(read("I'M ON JULIE I AGREED TO THIS"), 6);
    expect(
      read(
        'I MANJANI I AGREE TO THIS CONVERSATION BEING RECORDED IN TURN INTO '
        'TEXT',
      ),
      script.length,
    );
    expect(read('WHERE DID YOU PUT THE CAR KEYS'), lessThan(3));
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

  test('Malayalam is found by its sound, more easily near clear Malayalam', () {
    Again at(int second, {bool sure = false}) => (
      start: Duration(seconds: second),
      end: Duration(seconds: second + 8),
      sure: sure,
    );
    List<int> found(Map<Again, double> sounds) => [
      for (final w in malayalamIn([...sounds.keys], sounds)) w.start.inSeconds,
    ];
    expect(found({at(0): .1, at(8): .9}), [8], reason: 'no words were odd');
    expect(found({at(0): .3, at(8): .9, at(100): .3}), [0, 8]);
    expect(found({at(0): .3, at(8): .3}), isEmpty);
    expect(malayalamIn([at(0, sure: true)], {}), [at(0, sure: true)]);
  });

  test('English is told from other languages by its words', () {
    final file = File('${Directory.systemTemp.createTempSync().path}/d')
      ..writeAsStringSync("we W IY1\nshall SH AE1 L\nstart S T\nstart(2) S\n");
    addTearDown(() => file.parent.deleteSync(recursive: true));
    final english = EnglishWords(file.path, ['Anjali Nair']);
    Language judge(String text, double seconds) =>
        english.judge(text.split(' '), seconds);
    expect(judge('Shall we start, Anjali?', 2), Language.english);
    expect(judge('Police parayuna danuseriche we', 3), Language.other);
    expect(judge('We start.', 1), Language.english);
    expect(judge('Oru', 1), Language.unsure);
    expect(judge('Shall we start', 7), Language.unsure, reason: 'few words');
    expect(judge('', 8), Language.unsure, reason: 'nothing written');
  });

  test('Malayalam that got stuck is shortened, and words get times', () {
    expect(withoutRepeats('ശരി നുനുനുനുനുനുനു'), 'ശരി നു');
    expect(withoutRepeats('വളരെ വളരെ നല്ലത്'), 'വളരെ വളരെ നല്ലത്');
    expect(spreadWords('ab cdef', 6), [(0, 'ab'), (2, 'cdef')]);
    expect(spreadWords('', 6), isEmpty);
  });
}
