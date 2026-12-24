/// One readable line of the conversation.
class Line {
  const Line({
    required this.start,
    required this.end,
    required this.text,
    this.speaker,
    this.edited = false,
  });

  factory Line.fromJson(Map<String, dynamic> j) => Line(
    start: Duration(milliseconds: j['start'] as int),
    end: Duration(milliseconds: j['end'] as int),
    text: j['text'] as String,
    speaker: j['speaker'] as String?,
    edited: j['edited'] as bool? ?? false,
  );

  final Duration start;
  final Duration end;
  final String text;

  /// The person's id, or null when unknown.
  final String? speaker;
  final bool edited;

  Line withText(String text) =>
      Line(start: start, end: end, text: text, speaker: speaker, edited: true);

  Line saidBy(String? speaker) => Line(
    start: start,
    end: end,
    text: text,
    speaker: speaker,
    edited: edited,
  );

  Map<String, dynamic> toJson() => {
    'start': start.inMilliseconds,
    'end': end.inMilliseconds,
    'text': text,
    'speaker': ?speaker,
    if (edited) 'edited': true,
  };
}

/// A stretch that may be Malayalam, still to be heard again. [sure] when it is:
/// others are first judged by their sound.
typedef Again = ({Duration start, Duration end, bool sure});

class Transcript {
  const Transcript({
    this.lines = const [],
    this.doneUntil = Duration.zero,
    this.again = const [],
  });

  factory Transcript.fromJson(Map<String, dynamic> j) => Transcript(
    lines: [
      for (final l in j['lines'] as List)
        Line.fromJson(l as Map<String, dynamic>),
    ],
    doneUntil: Duration(milliseconds: j['doneUntil'] as int),
    again: [
      for (final a in j['again'] as List? ?? const [])
        (
          start: Duration(milliseconds: (a as Map)['start'] as int),
          end: Duration(milliseconds: a['end'] as int),
          sure: a['sure'] as bool,
        ),
    ],
  );

  final List<Line> lines;

  /// How far into the audio the text goes. An interrupted run continues here.
  final Duration doneUntil;

  /// Empty once the transcript is finished.
  final List<Again> again;

  /// With the [lines] and [again] of the next piece.
  Transcript extended(Duration end, List<Line> more, List<Again> toHear) =>
      Transcript(
        lines: [...lines, ...more],
        doneUntil: end,
        again: [...again, ...toHear],
      );

  /// With only the stretches that turned out to be worth hearing again.
  Transcript judged(List<Again> toHear) =>
      Transcript(lines: lines, doneUntil: doneUntil, again: toHear);

  /// With [better] lines for a stretch that was heard again. Without any, the
  /// first guess stays: that beats a silent gap.
  Transcript improved(Again stretch, List<Line> better) => Transcript(
    doneUntil: doneUntil,
    again: [
      for (final a in again)
        if (a != stretch) a,
    ],
    lines: better.isEmpty
        ? lines
        : [
            ...lines.where((l) => l.start < stretch.start),
            ...better,
            ...lines.where((l) => l.start >= stretch.end),
          ],
  );

  Map<String, dynamic> toJson() => {
    'doneUntil': doneUntil.inMilliseconds,
    if (again.isNotEmpty)
      'again': [
        for (final a in again)
          {
            'start': a.start.inMilliseconds,
            'end': a.end.inMilliseconds,
            'sure': a.sure,
          },
      ],
    'lines': [for (final l in lines) l.toJson()],
  };

  /// The lines that [marks] fall in.
  Set<int> markedBy(List<Duration> marks) => {
    for (final m in marks) ?lineAt(m),
  };

  /// The line being spoken at [at], or the last one before it.
  int? lineAt(Duration at) {
    final i = lines.lastIndexWhere((l) => l.start <= at);
    return i < 0 ? (lines.isEmpty ? null : 0) : i;
  }
}

const _longLine = 160;
const _phrasePause = .8;
const _sentencePause = .6;
const _sameSpeakerPause = 1.2;
const _longPause = 2.5;

typedef _Phrase = ({double start, double last, String text, String? speaker});

/// A word and when it starts, in seconds from the start of the piece.
typedef Word = (double, String);

/// Joins the speech model's word pieces.
List<Word> wordsFrom(List<String> tokens, List<double> times) {
  final words = <(double, StringBuffer)>[];
  for (var i = 0; i < tokens.length && i < times.length; i++) {
    final token = tokens[i].replaceAll('▁', ' ');
    if (token.startsWith(' ') || words.isEmpty) {
      words.add((times[i], StringBuffer()));
    }
    words.last.$2.write(token.trim());
  }
  return [
    for (final (time, text) in words)
      if (text.isNotEmpty) (time, '$text'),
  ];
}

/// Groups words into lines, breaking where people pause or someone else
/// speaks. [speakerAt] uses seconds from the start of the piece.
List<Line> linesFrom(
  List<Word> words, {
  required Duration start,
  required Duration end,
  String? Function(double seconds)? speakerAt,
}) {
  Duration at(double seconds) =>
      start + Duration(milliseconds: (seconds * 1000).round());
  final lines = <Line>[];
  _Phrase? line;
  void finish(Duration until) {
    if (line case final l?) {
      lines.add(
        Line(start: at(l.start), end: until, text: l.text, speaker: l.speaker),
      );
    }
  }

  for (final next in _phrases(words, speakerAt ?? (_) => null)) {
    if (line case final l?) {
      final pause = next.start - l.last;
      final wanted = l.speaker == null ? _sentencePause : _sameSpeakerPause;
      final breaks =
          next.speaker != l.speaker ||
          pause >= _longPause ||
          _endsSentence(l.text) &&
              (pause >= wanted || l.text.length >= _longLine);
      if (!breaks) {
        line = (
          start: l.start,
          last: next.last,
          text: '${l.text} ${next.text}',
          speaker: l.speaker,
        );
        continue;
      }
      finish(at(next.start));
    }
    line = next;
  }
  finish(end);
  return lines;
}

bool _endsSentence(String text) => RegExp(r'[.?!]$').hasMatch(text);

/// Speakers are decided per phrase, by majority: people rarely change in the
/// middle of one, and single words are too short to recognise a voice.
Iterable<_Phrase> _phrases(
  List<Word> words,
  String? Function(double) speakerAt,
) sync* {
  var from = 0;
  for (var i = 0; i < words.length; i++) {
    final last = i == words.length - 1;
    if (!last &&
        !_endsSentence(words[i].$2) &&
        words[i + 1].$1 - words[i].$1 < _phrasePause) {
      continue;
    }
    final phrase = words.sublist(from, i + 1);
    final votes = <String?, int>{};
    for (final (time, _) in phrase) {
      votes.update(speakerAt(time), (n) => n + 1, ifAbsent: () => 1);
    }
    yield (
      start: phrase.first.$1,
      last: phrase.last.$1,
      text: phrase.map((w) => w.$2).join(' '),
      speaker: votes.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    );
    from = i + 1;
  }
}
