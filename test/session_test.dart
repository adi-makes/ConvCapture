import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:convocapture/core/audio/recorder.dart';
import 'package:convocapture/core/audio/wav.dart';
import 'package:convocapture/core/providers.dart';
import 'package:convocapture/core/sessions/session.dart';
import 'package:convocapture/core/sessions/session_store.dart';
import 'package:convocapture/core/speech/transcript.dart';
import 'package:convocapture/core/speech/transcription.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory dir;
  late SessionStore store;
  late FakeRecorder recorder;
  late FakeTranscriber transcriber;
  late ProviderContainer container;

  CurrentSessionNotifier current() =>
      container.read(currentSessionProvider.notifier);
  Session session() => container.read(currentSessionProvider)!;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('convocapture');
    store = SessionStore(dir.path);
    recorder = FakeRecorder();
    transcriber = FakeTranscriber();
    container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        recorderProvider.overrideWithValue(recorder),
        transcriberProvider.overrideWithValue(transcriber),
        speechHostProvider.overrideWithValue(FakeSpeechHost()),
      ],
    );
  });
  tearDown(() async {
    await container.read(transcriptionProvider.notifier).hold();
    container.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> setUpPeople() async {
    await current().begin();
    await current().addPerson('Meera');
    await current().addPerson('Joseph');
  }

  test('recording is refused until everyone has agreed', () async {
    await current().begin();
    await expectLater(current().start(), throwsStateError);
    await current().addPerson('Meera');
    await current().addPerson('Joseph');
    await current().agree(session().people.first.id, hasVoice: true);
    await expectLater(current().start(), throwsStateError);
    await expectLater(() async => current().resume(), throwsStateError);
    expect(recorder.calls, isEmpty);

    await current().agree(session().people.last.id, hasVoice: false);
    await current().start();
    expect(recorder.calls, ['start']);
  });

  test('someone joining blocks resume until they agree', () async {
    await current().begin();
    await current().addPerson('Meera');
    await current().agree(session().people.first.id, hasVoice: true);
    await current().start();
    await current().addPerson('Joseph');
    await expectLater(() async => current().resume(), throwsStateError);
    expect(recorder.calls, isNot(contains('resume')));
  });

  test('empty and repeated names are refused', () async {
    await current().begin();
    expect(await current().addPerson('  '), isFalse);
    expect(await current().addPerson('Meera'), isTrue);
    expect(await current().addPerson(' meera '), isFalse);
  });

  test('a failed start keeps the people and their agreement', () async {
    await setUpPeople();
    for (final p in session().people) {
      await current().agree(p.id, hasVoice: false);
    }
    recorder.startError = 'failed';
    await expectLater(current().start(), throwsA(isA<RecorderException>()));
    expect(session().state, SessionState.consent);
    expect(session().everyoneAgreed, isTrue);
  });

  test('stopping saves the session; refreshing leaves drafts alone', () async {
    await container.read(sessionsProvider.future);
    await setUpPeople();
    final id = session().id;
    await container.read(sessionsProvider.notifier).refresh();
    expect(await store.load(id), isNotNull);

    for (final p in session().people) {
      await current().agree(p.id, hasVoice: false);
    }
    await current().start();
    await current().mark(const Duration(seconds: 3));
    await current().stop();
    final saved = (await container.read(sessionsProvider.future)).single;
    expect(saved.state, SessionState.recorded);
    expect(saved.marks, [const Duration(seconds: 3)]);
  });

  test('removing a person deletes their voice sample', () async {
    await setUpPeople();
    final id = session().people.first.id;
    final voice = store.voice(session().id, id)..createSync(recursive: true);
    await current().removePerson(id);
    expect(voice.existsSync(), isFalse);
  });

  test('delete and discard leave nothing behind', () async {
    await setUpPeople();
    await current().discard();
    expect(Directory('${dir.path}/sessions').listSync(), isEmpty);
  });

  group('after a crash', () {
    Future<void> interrupted(String id, {required int audioBytes}) async {
      await store.save(
        Session(
          id: id,
          createdAt: DateTime(2026),
          state: SessionState.recording,
          people: [Person(id: 'p', name: 'Meera', agreedAt: DateTime(2026))],
        ),
      );
      // Header sizes are stale, as they are when the app is killed.
      store.audio(id).writeAsBytesSync(Uint8List(44 + audioBytes));
    }

    test('the recording is repaired and kept', () async {
      await interrupted('a', audioBytes: 64001);
      final rescued = (await store.loadAll(rescue: true)).single;
      expect(rescued.recovered, isTrue);
      expect(rescued.duration, const Duration(seconds: 2));
      expect(rescued.people.single.name, 'Meera');
      final bytes = store.audio('a').readAsBytesSync();
      expect(bytes.length, 44 + 64000);
      expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
      expect(ByteData.sublistView(bytes).getUint32(40, Endian.little), 64000);
    });

    test('damaged details do not lose the audio', () async {
      await interrupted('a', audioBytes: 32000);
      File('${dir.path}/sessions/a/session.json').writeAsStringSync('{"id"');
      expect((await store.loadAll(rescue: true)).single.recovered, isTrue);
      expect(store.audio('a').existsSync(), isTrue);
    });

    test('drafts without audio are removed, voices included', () async {
      await interrupted('a', audioBytes: 0);
      expect(await store.loadAll(rescue: true), isEmpty);
      expect(Directory('${dir.path}/sessions/a').existsSync(), isFalse);
    });

    test('a recording still running is left alone', () async {
      await interrupted('a', audioBytes: 32000);
      expect(await store.loadAll(keepId: 'a', rescue: true), isEmpty);
      expect((await store.load('a'))!.state, SessionState.recording);
    });
  });

  group('transcripts', () {
    TranscriptionNotifier writer() =>
        container.read(transcriptionProvider.notifier);

    Future<void> recorded(String id, {int attempts = 0}) => store.save(
      Session(
        id: id,
        createdAt: DateTime(2026, 1, int.parse(id)),
        state: SessionState.recorded,
        attempts: attempts,
      ),
    );
    Future<void> until(FutureOr<bool> Function() ready) async {
      for (var i = 0; i < 200; i++) {
        if (await ready()) return;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      fail('Timed out');
    }

    test('are written oldest first and saved piece by piece', () async {
      await recorded('1');
      await recorded('2');
      unawaited(writer().next());
      await until(() => transcriber.running);
      expect(transcriber.path, store.audio('1').path);
      transcriber.piece(5, 'One.');
      await until(() async => await store.loadTranscript('1') != null);
      expect((await store.load('1'))!.state, SessionState.recorded);
      transcriber.finish();
      await until(() => transcriber.path == store.audio('2').path);
      expect((await store.load('1'))!.state, SessionState.ready);
      transcriber.finish();
      await until(() => container.read(transcriptionProvider) == null);
    });

    test('give way to a recording, then continue where they were', () async {
      await recorded('1');
      unawaited(writer().next());
      await until(() => transcriber.running);
      transcriber.piece(5, 'One.');
      await until(() async => await store.loadTranscript('1') != null);

      await setUpPeople();
      for (final p in session().people) {
        await current().agree(p.id, hasVoice: false);
      }
      await current().start();
      expect(recorder.calls, contains('start'));
      await until(() => container.read(transcriptionProvider) == null);
      expect(transcriber.running, isFalse);
      expect((await store.load('1'))!.attempts, 0);

      await current().discard();
      await until(() => transcriber.running);
      expect(transcriber.from, const Duration(seconds: 5));
      transcriber
        ..piece(9, 'Two.')
        ..finish();
      await until(
        () async => (await store.load('1'))!.state == SessionState.ready,
      );
      final lines = (await store.loadTranscript('1'))!.lines;
      expect(lines.map((l) => l.text), ['One.', 'Two.']);
    });

    test(
      'hear parts that are not English again, even if interrupted',
      () async {
        await recorded('1');
        Future<List<String>> texts() async => [
          for (final l in (await store.loadTranscript('1'))?.lines ?? <Line>[])
            l.text,
        ];
        unawaited(writer().next());
        await until(() => transcriber.running);
        transcriber
          ..piece(5, 'One.')
          ..piece(9, 'randu', again: true)
          ..piece(12, 'mm', again: true)
          ..piece(15, 'Four.');
        await until(() async => (await texts()).length == 4);
        await writer().hold();
        writer().release();
        await until(() => transcriber.running);
        expect(transcriber.from, const Duration(seconds: 15));
        final [second, third] = transcriber.waiting;
        expect(second.start, const Duration(seconds: 5));
        expect(third.end, const Duration(seconds: 12));

        transcriber
          ..hearAgain(second, ['രണ്ട്', 'ശരി'])
          ..hearAgain(third, [])
          ..finish();
        await until(
          () async => (await store.load('1'))!.state == SessionState.ready,
        );
        expect(await texts(), ['One.', 'രണ്ട്', 'ശരി', 'mm', 'Four.']);
        final saved = (await store.loadTranscript('1'))!;
        expect(saved.again, isEmpty);
        expect(saved.doneUntil, const Duration(seconds: 15));
      },
    );

    test('that keep crashing the app are given up, then retried', () async {
      await recorded('1', attempts: 2);
      await writer().next();
      final failed = (await store.load('1'))!;
      expect(failed.state, SessionState.failed);
      expect(transcriber.running, isFalse);
      unawaited(writer().retry(failed));
      await until(() => transcriber.running);
      transcriber.finish();
      await until(
        () async => (await store.load('1'))!.state == SessionState.ready,
      );
    });

    test('that fail say so', () async {
      await recorded('1');
      unawaited(writer().next());
      await until(() => transcriber.running);
      transcriber.fail();
      await until(
        () async => (await store.load('1'))!.state == SessionState.failed,
      );
    });

    test('keep a name given while they are written', () async {
      await recorded('1');
      unawaited(writer().next());
      await until(() => transcriber.running);
      await container.read(sessionsProvider.notifier).rename('1', 'Hall');
      transcriber
        ..piece(5, 'One.')
        ..finish();
      await until(
        () async => (await store.load('1'))!.state == SessionState.ready,
      );
      expect((await store.load('1'))!.name, 'Hall');
    });

    test('leave nothing when deleted half way', () async {
      await recorded('1');
      unawaited(writer().next());
      await until(() => transcriber.running);
      transcriber.piece(5, 'One.');
      await container.read(sessionsProvider.notifier).delete('1');
      await until(() => container.read(transcriptionProvider) == null);
      expect(Directory('${dir.path}/sessions').listSync(), isEmpty);
    });
  });

  test('a missing file has no length', () async {
    expect(await repairWav(File('${dir.path}/none.wav')), Duration.zero);
  });
}
