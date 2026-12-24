/// One readable line of the conversation.
class Line {
  const Line({
    required this.start,
    required this.end,
    required this.text,
    this.edited = false,
  });

  factory Line.fromJson(Map<String, dynamic> j) => Line(
    start: Duration(milliseconds: j['start'] as int),
    end: Duration(milliseconds: j['end'] as int),
    text: j['text'] as String,
    edited: j['edited'] as bool? ?? false,
  );

  final Duration start;
  final Duration end;
  final String text;
  final bool edited;

  Map<String, dynamic> toJson() => {
    'start': start.inMilliseconds,
    'end': end.inMilliseconds,
    'text': text,
    if (edited) 'edited': true,
  };
}

class Transcript {
  const Transcript({this.lines = const [], this.doneUntil = Duration.zero});

  factory Transcript.fromJson(Map<String, dynamic> j) => Transcript(
    lines: [
      for (final l in j['lines'] as List)
        Line.fromJson(l as Map<String, dynamic>),
    ],
    doneUntil: Duration(milliseconds: j['doneUntil'] as int),
  );

  final List<Line> lines;

  /// How far into the audio the text goes. An interrupted run continues here.
  final Duration doneUntil;

  Map<String, dynamic> toJson() => {
    'doneUntil': doneUntil.inMilliseconds,
    'lines': [for (final l in lines) l.toJson()],
  };

  /// The line being spoken at [at], or the last one before it.
  int? lineAt(Duration at) {
    final i = lines.lastIndexWhere((l) => l.start <= at);
    return i < 0 ? (lines.isEmpty ? null : 0) : i;
  }
}

const _longLine = 160;
const _shortPause = .6;
const _longPause = 1.5;

/// Groups recognised word pieces into lines, breaking where people pause.
/// [times] are seconds from the start of the piece.
List<Line> linesFrom(
  List<String> tokens,
  List<double> times, {
  required Duration start,
  required Duration end,
}) {
  final words = <(double, StringBuffer)>[];
  for (var i = 0; i < tokens.length && i < times.length; i++) {
    final token = tokens[i].replaceAll('▁', ' ');
    if (token.startsWith(' ') || words.isEmpty) {
      words.add((times[i], StringBuffer()));
    }
    words.last.$2.write(token.trim());
  }

  Duration at(double seconds) =>
      start + Duration(milliseconds: (seconds * 1000).round());
  final lines = <Line>[];
  var text = '';
  var began = 0.0;
  for (final (i, (time, buffer)) in words.indexed) {
    final word = '$buffer';
    if (word.isEmpty) continue;
    if (text.isEmpty) began = time;
    text = text.isEmpty ? word : '$text $word';
    final next = i + 1 < words.length ? words[i + 1].$1 : null;
    final pause = next == null ? double.infinity : next - time;
    final sentenceEnd = RegExp(r'[.?!]$').hasMatch(word);
    if (pause >= _longPause ||
        sentenceEnd && (pause >= _shortPause || text.length >= _longLine)) {
      lines.add(
        Line(start: at(began), end: next == null ? end : at(next), text: text),
      );
      text = '';
    }
  }
  if (text.isNotEmpty) lines.add(Line(start: at(began), end: end, text: text));
  return lines;
}
