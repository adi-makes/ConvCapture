import 'dart:io';

import 'package:convocapture/app/app.dart';
import 'package:convocapture/core/audio/recorder.dart';
import 'package:convocapture/core/audio/player.dart';
import 'package:convocapture/core/providers.dart';
import 'package:convocapture/core/sessions/session.dart';
import 'package:convocapture/core/sessions/session_store.dart';
import 'package:convocapture/core/speech/transcript.dart';
import 'package:convocapture/core/speech/transcription.dart';
import 'package:convocapture/features/consent/consent_screen.dart';
import 'package:convocapture/features/consent/voice_sheet.dart';
import 'package:convocapture/features/session/session_actions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

/// Keeps sessions in memory: real files do not finish in fake test time.
class MemoryStore extends SessionStore {
  MemoryStore() : super(Directory.systemTemp.path);
  final sessions = <String, Session>{};
  final deletedVoices = <String>[];

  @override
  Future<void> save(Session s) async => sessions[s.id] = s;
  @override
  Future<Session?> load(String id) async => sessions[id];
  @override
  Future<void> delete(String id) async => sessions.remove(id);
  @override
  Future<void> deleteVoice(String id, String personId) async =>
      deletedVoices.add(personId);
  @override
  Future<List<Session>> loadAll({String? keepId, bool rescue = false}) async =>
      sessions.values.where((s) => s.finished).toList();

  String? exported;
  @override
  Future<File> export(String name, String content) async {
    exported = content;
    return File(name);
  }

  final transcripts = <String, Transcript>{};
  @override
  Future<void> saveTranscript(String id, Transcript t) async =>
      transcripts[id] = t;
  @override
  Future<Transcript?> loadTranscript(String id) async => transcripts[id];
}

class QuietRecorder extends FakeRecorder {
  @override
  Future<void> startSample(String path) async => calls.add('startSample');
  @override
  Future<void> start(String sessionId, String path) async {
    calls.add('start');
    current = RecorderStatus(
      active: true,
      recording: true,
      sessionId: sessionId,
    );
  }
}

void main() {
  late QuietRecorder recorder;
  late MemoryStore store;
  late FakeTranscriber transcriber;
  late FakePlayer player;
  late FakeSpeechHost host;
  late FakeFollower follower;

  // Widget tests draw text in a blocky font unless Inter is loaded.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await font.load();
  });

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    recorder = QuietRecorder();
    store = MemoryStore();
    transcriber = FakeTranscriber();
    player = FakePlayer();
    host = FakeSpeechHost();
    follower = FakeFollower();
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recorderProvider.overrideWithValue(recorder),
          storeProvider.overrideWithValue(store),
          transcriberProvider.overrideWithValue(transcriber),
          speechHostProvider.overrideWithValue(host),
          sentenceFollowerProvider.overrideWithValue(follower),
          playerProvider.overrideWithValue(player),
        ],
        child: const ConvoCaptureApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> add(WidgetTester tester, String name) async {
    await tester.scrollUntilVisible(
      find.byType(TextField),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ConsentScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.enterText(find.byType(TextField), name);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> speak(WidgetTester tester, int ms, {double level = .1}) async {
    recorder.sampleEvents.add(
      RecorderStatus(
        active: true,
        recording: true,
        elapsed: Duration(milliseconds: ms),
        level: level,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('full flow at ${scale}x text', (tester) async {
      await open(tester, textScale: scale);
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      await add(tester, 'Meera');
      expect(recorder.calls, isEmpty, reason: 'nobody has agreed yet');

      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      expect(recorder.calls, isEmpty, reason: 'start is locked');

      await tester.tap(find.bySemanticsLabel('Meera: I agree'));
      await tester.pumpAndSettle();
      expect(recorder.calls, ['startSample']);
      await speak(tester, 9000);
      expect(find.text('Voice added'), findsNothing, reason: 'only noise');
      follower.hear(4600, follower.words.length - 1);
      await speak(tester, 9100);
      expect(find.text('Voice added'), findsNothing, reason: 'still reading');
      follower.hear(4700, follower.words.length);
      await speak(tester, 9200);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text('Voice added'), findsOneWidget);

      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      expect(recorder.calls.last, 'start');
      expect(find.text('Recording'), findsOneWidget);
      expect(find.text('Meera agreed'), findsOneWidget);

      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(find.text('Writing your transcript'), findsNothing);
      expect(find.text('Getting ready'), findsOneWidget);

      transcriber.piece(5, 'So the hall is free.', progress: .5);
      await tester.pumpAndSettle();
      expect(find.text('Writing your transcript'), findsOneWidget);
      transcriber.piece(9, 'I can bring two irons.');
      transcriber.finish();
      await tester.pumpAndSettle();
      expect(store.sessions.values.single.state, SessionState.ready);

      // Play from a line, then correct it.
      await tester.tap(find.text('I can bring two irons.'));
      await tester.pumpAndSettle();
      expect(player.playedFrom, const Duration(seconds: 5));
      await tester.ensureVisible(find.text('Fix the text'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fix the text'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'I can bring 2 irons.');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('I can bring 2 irons.'), findsOneWidget);
      final saved = store.transcripts.values.single.lines;
      expect(saved.first.text, 'So the hall is free.');
      expect(saved.last.edited, isTrue);

      // Say who spoke, correct a name, and share.
      await tester.ensureVisible(find.text('Unknown').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unknown').first);
      await tester.pumpAndSettle();
      expect(find.text('Who said this?'), findsOneWidget);
      await tester.tap(find.text('Meera').last);
      await tester.pumpAndSettle();
      expect(
        store.transcripts.values.single.lines.first.speaker,
        store.sessions.values.single.people.first.id,
      );
      await tester.scrollUntilVisible(
        find.text('Everyone who agreed'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Meera').last);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Meera').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Mira');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.sessions.values.single.people.first.name, 'Mira');
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Text'));
      await tester.pumpAndSettle();
      expect(store.exported, contains('Mira, 0:00\nSo the hall is free.'));
      expect(host.shared, endsWith('.txt'));
    });
  }

  testWidgets('a conversation can be renamed, scrubbed and deleted', (
    tester,
  ) async {
    await open(tester);
    await store.save(
      Session(
        id: 'a',
        createdAt: DateTime(2026, 1, 1, 9),
        state: SessionState.ready,
        duration: const Duration(minutes: 10),
      ),
    );
    await store.saveTranscript(
      'a',
      const Transcript(
        lines: [
          Line(start: Duration.zero, end: Duration(minutes: 4), text: 'One.'),
          Line(
            start: Duration(minutes: 4),
            end: Duration(minutes: 10),
            text: 'Two.',
          ),
        ],
      ),
    );
    final app = ProviderScope.containerOf(
      tester.element(find.byType(ConvoCaptureApp)),
    );
    await app.read(sessionsProvider.notifier).refresh();
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('More for Conversation at 9:00 am'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Hall booking');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.sessions['a']!.name, 'Hall booking');

    await tester.tap(find.text('Hall booking'));
    await tester.pumpAndSettle();
    final slider = tester.getRect(find.byType(Slider));
    await tester.dragFrom(
      slider.centerLeft + const Offset(24, 0),
      Offset(slider.width / 2 - 24, 0),
    );
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(player.movedTo!.inMinutes, closeTo(5, 1));
    expect(player.playedFrom, isNull, reason: 'it was not playing');

    await tester.tap(find.byType(MoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.sessions, isEmpty);
    expect(find.text('Conversations'), findsWidgets);
  });

  test('sound bars ignore background noise and show a voice', () {
    final meter = SoundMeter();
    // The levels of a quiet room on a real phone, about -44 dB.
    final noise = [
      for (var i = 0; i < 40; i++) meter.add(.006 + i % 3 * .0005),
    ];
    expect(noise.every((bar) => bar < .05), isTrue);
    expect(meter.add(.05), greaterThan(.6));
  });

  testWidgets('closing the voice sheet early is not agreeing', (tester) async {
    await open(tester);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    await add(tester, 'Meera');
    await tester.tap(find.bySemanticsLabel('Meera: I agree'));
    await tester.pumpAndSettle();
    await speak(tester, 1000);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(recorder.calls.last, 'stopSample');
    expect(store.deletedVoices, hasLength(1));
    expect(find.text('Agreed'), findsNothing);
  });

  testWidgets('reopening during a recording shows it', (tester) async {
    recorder = QuietRecorder();
    store = MemoryStore();
    final container = ProviderContainer(
      overrides: [
        recorderProvider.overrideWithValue(recorder),
        storeProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await store.save(
      Session(
        id: 'a',
        createdAt: DateTime(2026),
        state: SessionState.recording,
        people: [Person(id: 'p', name: 'Meera', agreedAt: DateTime(2026))],
      ),
    );
    await recorder.start('a', '');
    expect(
      await container.read(currentSessionProvider.notifier).reconnect(),
      isTrue,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ConvoCaptureApp(recordingNow: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Meera agreed'), findsOneWidget);
  });

  testWidgets('a refused microphone explains itself', (tester) async {
    await open(tester);
    recorder.permission = Permission.blocked;
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    await add(tester, 'Meera');
    await tester.tap(find.bySemanticsLabel('Meera: I agree'));
    await tester.pumpAndSettle();
    expect(find.text('The microphone is not allowed yet'), findsOneWidget);
    expect(recorder.calls, isNot(contains('startSample')));
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the screen says paused when a call takes over', (tester) async {
    await open(tester);
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    await add(tester, 'Meera');
    await tester.tap(find.bySemanticsLabel('Meera: I agree'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip the voice sample'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start recording'));
    await tester.pumpAndSettle();
    recorder.recordingEvents.add(
      const RecorderStatus(active: true, reason: 'interrupted'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
    expect(find.textContaining('A call or another app'), findsOneWidget);
  });
}
