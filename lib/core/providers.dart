import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio/recorder.dart';
import 'audio/wav.dart';
import 'sessions/session.dart';
import 'sessions/session_store.dart';
import 'speech/transcription.dart';

final recorderProvider = Provider<Recorder>((ref) => NativeRecorder());

/// Set in main(), once the app's private folder is known.
final storeProvider = Provider<SessionStore>(
  (ref) => throw UnimplementedError(),
);

final sessionsProvider = AsyncNotifierProvider<SessionsNotifier, List<Session>>(
  SessionsNotifier.new,
);

class SessionsNotifier extends AsyncNotifier<List<Session>> {
  @override
  Future<List<Session>> build() => _load(rescue: true);

  Future<List<Session>> _load({bool rescue = false}) => ref
      .read(storeProvider)
      .loadAll(keepId: ref.read(currentSessionProvider)?.id, rescue: rescue);

  Future<void> _changes = Future.value();

  /// Edits the saved details, one edit at a time, so an edit made while the
  /// transcript is being written is not lost. Does nothing if it was deleted.
  Future<void> change(String id, Session Function(Session) edit) =>
      _changes = _changes.catchError((_) {}).then((_) async {
        final store = ref.read(storeProvider);
        final session = await store.load(id);
        if (session == null) return;
        await store.save(edit(session));
        await refresh();
      });

  Future<void> rename(String id, String name) =>
      change(id, (s) => s.copyWith(name: name));

  /// Corrects the spelling of a person's name.
  Future<void> renamePerson(String id, String personId, String name) => change(
    id,
    (s) => s.copyWith(
      people: [for (final p in s.people) p.id == personId ? p.named(name) : p],
    ),
  );

  Future<void> refresh() async => state = AsyncData(await _load());

  Future<void> delete(String id) async {
    final transcription = ref.read(transcriptionProvider.notifier);
    await transcription.forget(id);
    await ref.read(storeProvider).delete(id);
    await refresh();
    transcription.next();
  }
}

/// The session being set up or recorded right now, if any.
final currentSessionProvider =
    NotifierProvider<CurrentSessionNotifier, Session?>(
      CurrentSessionNotifier.new,
    );

class CurrentSessionNotifier extends Notifier<Session?> {
  Recorder get _recorder => ref.read(recorderProvider);
  SessionStore get _store => ref.read(storeProvider);
  TranscriptionNotifier get _transcription =>
      ref.read(transcriptionProvider.notifier);

  @override
  Session? build() => null;

  Future<void> _save(Session session) async {
    await _store.save(session);
    state = session;
  }

  /// Picks up a recording that kept running while the app was closed.
  Future<bool> reconnect() async {
    final status = await _recorder.status();
    if (!status.active || status.sessionId == null) return false;
    _transcription.hold();
    state =
        await _store.load(status.sessionId!) ??
        Session(
          id: status.sessionId!,
          createdAt: DateTime.now(),
          state: SessionState.recording,
        );
    return true;
  }

  Future<void> begin() {
    final now = DateTime.now();
    return _save(Session(id: '${now.microsecondsSinceEpoch}', createdAt: now));
  }

  /// Returns false if the name is empty or already listed.
  Future<bool> addPerson(String rawName) async {
    final name = rawName.trim();
    final taken = state!.people.any(
      (p) => p.name.toLowerCase() == name.toLowerCase(),
    );
    if (name.isEmpty || taken) return false;
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    await _save(
      state!.copyWith(
        people: [
          ...state!.people,
          Person(id: id, name: name),
        ],
      ),
    );
    return true;
  }

  Future<void> removePerson(String id) async {
    await _store.deleteVoice(state!.id, id);
    await _save(
      state!.copyWith(people: [...state!.people.where((p) => p.id != id)]),
    );
  }

  Future<void> agree(String id, {required bool hasVoice}) => _save(
    state!.copyWith(
      people: [
        for (final p in state!.people)
          if (p.id == id)
            Person(
              id: p.id,
              name: p.name,
              agreedAt: DateTime.now(),
              hasVoice: hasVoice,
            )
          else
            p,
      ],
    ),
  );

  void _requireConsent() {
    if (state?.everyoneAgreed != true) {
      throw StateError('Recording needs everyone to agree first');
    }
  }

  Future<void> start() async {
    _requireConsent();
    final draft = state!;
    // The phone cannot do both well, and the recording matters more.
    _transcription.hold();
    // Saved first: if the app dies a moment later, the audio still has a home.
    await _save(draft.copyWith(state: SessionState.recording));
    try {
      await _recorder.start(draft.id, _store.audio(draft.id).path);
    } on RecorderException {
      await _save(draft);
      _transcription.release();
      rethrow;
    }
  }

  Future<void> pause() => _recorder.pause();

  Future<RecorderStatus> resume() {
    _requireConsent();
    return _recorder.resume();
  }

  Future<void> mark(Duration at) =>
      _save(state!.copyWith(marks: [...state!.marks, at]));

  /// Finishes the recording and returns the saved session.
  Future<Session> stop() async {
    final length =
        await _recorder.stop() ?? await repairWav(_store.audio(state!.id));
    final done = state!.copyWith(
      state: SessionState.recorded,
      duration: length,
    );
    await _save(done);
    state = null;
    await ref.read(sessionsProvider.notifier).refresh();
    _transcription.release();
    return done;
  }

  /// Stops and removes everything: audio, names and voice samples.
  Future<void> discard() async {
    final session = state;
    if (session == null) return;
    await _recorder.stop();
    await _store.delete(session.id);
    state = null;
    await ref.read(sessionsProvider.notifier).refresh();
    _transcription.release();
  }
}
