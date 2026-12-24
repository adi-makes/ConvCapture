import 'dart:io';

import 'package:convocapture/core/sessions/session.dart';
import 'package:convocapture/core/sessions/session_store.dart';
import 'package:convocapture/core/speech/export.dart';
import 'package:convocapture/core/speech/transcript.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final session = Session.fromJson({
    'id': '1',
    'createdAt': '2026-12-24T09:05:00.000',
    'state': 'ready',
    'people': [
      {'id': 'a', 'name': 'Meera <b>', 'agreedAt': '2026-12-24T09:04:00.000'},
    ],
    'marks': [6000],
    'durationMs': 120000,
  });
  const transcript = Transcript(
    doneUntil: Duration(minutes: 2),
    lines: [
      Line(
        start: Duration.zero,
        end: Duration(seconds: 5),
        text: 'Hello.',
        speaker: 'a',
      ),
      Line(
        start: Duration(seconds: 5),
        end: Duration(seconds: 9),
        text: '<script>*five*</script>',
      ),
    ],
  );
  String export(ExportFormat f) => exportTranscript(session, transcript, f);

  test('text names people, times and marks', () {
    final text = export(ExportFormat.text);
    expect(text, contains('Meera <b>, 0:00\nHello.'));
    expect(text, contains('Unknown, 0:05, marked\n'));
    expect(text, contains('agreed to be recorded'));
    expect(
      exportName(session, ExportFormat.text),
      'Conversation 2026-12-24 09.05.txt',
    );
  });

  test('lines by one person are joined under one name', () {
    const said = [
      Line(
        start: Duration.zero,
        end: Duration(seconds: 1),
        text: 'One.',
        speaker: 'a',
      ),
      Line(
        start: Duration(seconds: 1),
        end: Duration(seconds: 2),
        text: 'Two.',
        speaker: 'a',
      ),
    ];
    final text = exportTranscript(
      session.copyWith(marks: const []),
      const Transcript(doneUntil: Duration(seconds: 2), lines: said),
      ExportFormat.text,
    );
    expect(text, contains('0:00\nOne. Two.'));
  });

  test('spoken text cannot become code', () {
    final page = export(ExportFormat.webPage);
    expect(page, isNot(contains('<script>')));
    expect(page, isNot(contains('Meera <b>')));
    expect(page, isNot(contains('http')), reason: 'nothing is loaded');
    expect(export(ExportFormat.markdown), contains(r'\<script\>\*five\*'));
  });

  test('only one export is kept, and deleting removes it', () async {
    final files = Directory.systemTemp.createTempSync();
    addTearDown(() => files.deleteSync(recursive: true));
    final store = SessionStore(files.path);
    final first = await store.export('a.txt', 'one');
    final second = await store.export('b.txt', 'two');
    expect(first.existsSync(), isFalse);
    expect(second.readAsStringSync(), 'two');
    await store.delete('1');
    expect(second.existsSync(), isFalse);
  });
}
