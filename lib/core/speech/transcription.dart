import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/recorder.dart';
import '../providers.dart';
import '../sessions/session.dart';
import 'sentence_follower.dart';
import 'speech_host.dart';
import 'transcriber.dart';
import 'transcript.dart';

final transcriberProvider = Provider<Transcriber>((_) => SherpaTranscriber());
final sentenceFollowerProvider = Provider<SentenceFollower>(
  (_) => SherpaFollower(),
);
final speechHostProvider = Provider<SpeechHost>((_) => NativeSpeechHost());

/// A finished transcript. Refreshed after an edit.
final transcriptProvider = FutureProvider.autoDispose
    .family<Transcript, String>(
      (ref, id) async =>
          await ref.watch(storeProvider).loadTranscript(id) ??
          const Transcript(),
    );

/// Everything said in every finished conversation, for search.
final transcriptTextsProvider = FutureProvider.autoDispose<Map<String, String>>(
  (ref) async {
    final store = ref.watch(storeProvider);
    final sessions = await ref.watch(sessionsProvider.future);
    return {
      for (final s in sessions)
        if (await store.loadTranscript(s.id) case final t?)
          s.id: t.lines.map((l) => l.text).join(' '),
    };
  },
);

/// The transcript being written now.
class Writing {
  const Writing(this.sessionId, [this.progress]);
  final String sessionId;

  /// 0 to 1, or null while getting ready.
  final double? progress;
}

final transcriptionProvider = NotifierProvider<TranscriptionNotifier, Writing?>(
  TranscriptionNotifier.new,
);

/// Writes transcripts one at a time, oldest first, and saves after each piece.
class TranscriptionNotifier extends Notifier<Writing?> {
  static const _maxAttempts = 2;

  bool _held = false;
  Future<void>? _running;
  final _deleted = <String>{};

  /// Ends the current run early. Completes once its memory is released.
  Future<void> Function()? _stop;

  @override
  Writing? build() => null;

  /// Starts the next waiting transcript, if nothing else is running.
  Future<void> next() async {
    if (_held) return;
    await (_running ??= _run());
  }

  Future<void> _run() async {
    try {
      while (!_held) {
        final waiting = (await ref.read(sessionsProvider.future)).where(
          (s) => s.state == SessionState.recorded && !_deleted.contains(s.id),
        );
        if (waiting.isEmpty || _held) break;
        await _write(waiting.last);
      }
    } finally {
      _running = null;
      if (ref.mounted) {
        state = null;
        await ref.read(speechHostProvider).working(null);
      }
    }
  }

  /// Stops for as long as a recording is running. Completes once everything has
  /// stopped; a recording need not wait for that.
  Future<void> hold() async {
    _held = true;
    _stop?.call();
    await _running;
  }

  void release() {
    _held = false;
    next();
  }

  /// Stops writing about a session that is about to be deleted.
  Future<void> forget(String id) async {
    _deleted.add(id);
    if (state?.sessionId == id) await _stop?.call();
  }

  Future<void> retry(Session session) async {
    await _set(session, SessionState.recorded);
    await next();
  }

  /// Changes only these details: the name may have been edited meanwhile.
  Future<void> _set(Session session, SessionState state, {int attempts = 0}) =>
      ref
          .read(sessionsProvider.notifier)
          .change(
            session.id,
            (s) => s.copyWith(state: state, attempts: attempts),
          );

  Future<void> _write(Session session) async {
    if (session.attempts >= _maxAttempts) {
      return _set(session, SessionState.failed);
    }
    final store = ref.read(storeProvider);
    final host = ref.read(speechHostProvider);
    final stopped = Completer<void>();
    final released = Completer<void>();
    _stop = () {
      if (!stopped.isCompleted) stopped.complete();
      return released.future;
    };
    state = Writing(session.id);
    await _set(session, SessionState.recorded, attempts: session.attempts + 1);
    try {
      await host.working(0);
      final models = await Future.any<String?>([
        host.modelDir(),
        stopped.future.then((_) => null),
      ]);
      if (models == null) return;
      var written =
          await store.loadTranscript(session.id) ?? const Transcript();
      final pieces = StreamIterator(
        ref
            .read(transcriberProvider)
            .transcribe(
              store.audio(session.id).path,
              modelDir: models,
              from: written.doneUntil,
              voices: {
                for (final p in session.people)
                  if (p.hasVoice) p.id: store.voice(session.id, p.id).path,
              },
              strict: session.people.any((p) => !p.hasVoice),
              waiting: written.again,
              names: [for (final p in session.people) p.name],
            ),
      );
      var ended = false;
      try {
        while (!stopped.isCompleted) {
          final more = await Future.any([
            pieces.moveNext(),
            stopped.future.then((_) => false),
          ]);
          if (stopped.isCompleted) return;
          if (!more) {
            ended = true;
            break;
          }
          final piece = pieces.current;
          if (piece is Preparing) {
            state = Writing(session.id, piece.progress);
            await host.working(piece.progress);
            continue;
          }
          final first = written.doneUntil == Duration.zero;
          written = addPiece(written, piece);
          await store.saveTranscript(session.id, written);
          if (first) await _set(session, SessionState.recorded);
          state = Writing(session.id, piece.progress);
          await host.working(piece.progress);
        }
        if (stopped.isCompleted) return;
      } finally {
        if (!ended) await pieces.cancel();
      }
      await store.saveTranscript(session.id, written);
      await _set(session, SessionState.ready);
    } on RecorderException {
      await _set(session, SessionState.failed);
    } on StateError {
      await _set(session, SessionState.failed);
    } on FileSystemException {
      await _set(session, SessionState.failed);
    } finally {
      // Being interrupted by a recording is not a failure.
      if (stopped.isCompleted) await _set(session, SessionState.recorded);
      _stop = null;
      released.complete();
    }
  }

  /// Saves a correction.
  Future<void> edit(String id, int index, Line Function(Line) change) async {
    final store = ref.read(storeProvider);
    final transcript = await store.loadTranscript(id);
    if (transcript == null) return;
    await store.saveTranscript(
      id,
      Transcript(
        doneUntil: transcript.doneUntil,
        again: transcript.again,
        lines: [
          ...transcript.lines.take(index),
          change(transcript.lines[index]),
          ...transcript.lines.skip(index + 1),
        ],
      ),
    );
    ref.invalidate(transcriptProvider(id));
  }
}
