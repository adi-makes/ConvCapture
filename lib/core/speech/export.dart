import 'dart:convert';

import '../../app/format.dart';
import '../sessions/session.dart';
import 'transcript.dart';

enum ExportFormat {
  text('txt', 'text/plain'),
  webPage('html', 'text/html'),
  markdown('md', 'text/markdown');

  const ExportFormat(this.extension, this.mimeType);
  final String extension;
  final String mimeType;
}

const _note = 'Written automatically on a phone, so it may contain mistakes.';

/// Keeps paragraphs readable, and times frequent enough to be useful.
const _longTurn = 400;

typedef _Turn = ({String? name, Duration at, bool marked, String text});

List<_Turn> _turns(Session session, Transcript transcript) {
  final marked = transcript.markedBy(session.marks);
  final names = {for (final p in session.people) p.id: p.name};
  final known = transcript.lines.any((l) => l.speaker != null);
  final turns = <_Turn>[];
  for (final (i, l) in transcript.lines.indexed) {
    final next = (
      name: known ? names[l.speaker] ?? 'Unknown' : null,
      at: l.start,
      marked: marked.contains(i),
      text: l.text,
    );
    final last = turns.lastOrNull;
    if (known &&
        last != null &&
        !next.marked &&
        !last.marked &&
        next.name == last.name &&
        last.text.length < _longTurn) {
      turns.last = (
        name: last.name,
        at: last.at,
        marked: false,
        text: '${last.text} ${l.text}',
      );
    } else {
      turns.add(next);
    }
  }
  return turns;
}

String exportName(Session session, ExportFormat format) {
  final t = session.createdAt;
  String two(int n) => '$n'.padLeft(2, '0');
  return 'Conversation ${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}.${two(t.minute)}.${format.extension}';
}

String exportTranscript(
  Session session,
  Transcript transcript,
  ExportFormat format,
) {
  final turns = _turns(session, transcript);
  final about =
      '${fullDate(session.createdAt)}, ${roughLength(session.duration)}';
  final agreed = session.people.isEmpty
      ? null
      : '${session.names} agreed to be recorded.';
  return switch (format) {
    ExportFormat.text => _text(session, turns, about, agreed),
    ExportFormat.markdown => _markdown(session, turns, about, agreed),
    ExportFormat.webPage => _webPage(session, turns, about, agreed),
  };
}

String _head(_Turn t) =>
    [?t.name, clock(t.at), if (t.marked) 'marked'].join(', ');

String _text(Session s, List<_Turn> turns, String about, String? agreed) => [
  s.title,
  about,
  ?agreed,
  _note,
  for (final t in turns) '\n${_head(t)}\n${t.text}',
  '',
].join('\n');

String _markdown(Session s, List<_Turn> turns, String about, String? agreed) {
  // Keeps spoken text from turning into headings, links or HTML.
  String plain(String text) =>
      text.replaceAllMapped(RegExp(r'[\\`*_{}\[\]<>#|~]'), (m) => '\\${m[0]}');
  return [
    '# ${plain(s.title)}',
    about,
    if (agreed != null) plain(agreed),
    '_${_note}_',
    for (final t in turns) '**${plain(_head(t))}**  \n${plain(t.text)}',
    '',
  ].join('\n\n');
}

String _webPage(Session s, List<_Turn> turns, String about, String? agreed) {
  final safe = const HtmlEscape().convert;
  final lines = [
    for (final t in turns)
      '<section${t.marked ? ' class="marked"' : ''}>'
          '<h2>${safe(_head(t))}</h2><p>${safe(t.text)}</p></section>',
  ].join('\n');
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${safe(s.title)}</title>
<style>
body{font:18px/1.5 -apple-system,Inter,Roboto,"Segoe UI",sans-serif;color:#000;background:#fff;max-width:42rem;margin:0 auto;padding:32px 20px}
h1{font-size:32px;line-height:1.15;letter-spacing:-.02em;margin:0 0 8px}
header p{color:#636366;font-size:16px;margin:0}
section{margin:20px -12px 0;padding:8px 12px;border-radius:14px;break-inside:avoid}
section.marked{background:#e6f4ea}
h2{font-size:15px;margin:0;color:#636366}
.marked h2{color:#1f7a36}
section p{margin:2px 0 0;overflow-wrap:anywhere}
</style>
</head>
<body>
<header>
<h1>${safe(s.title)}</h1>
<p>${safe(about)}</p>
${agreed == null ? '' : '<p>${safe(agreed)}</p>\n'}<p>$_note</p>
</header>
<main>
$lines
</main>
</body>
</html>
''';
}
