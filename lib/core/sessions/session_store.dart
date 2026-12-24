import 'dart:convert';
import 'dart:io';

import '../audio/wav.dart';
import '../speech/transcript.dart';
import 'session.dart';

/// One folder per session: session.json, audio.wav, transcript.json, voices/.
class SessionStore {
  SessionStore(String filesDir)
    : _root = Directory('$filesDir/sessions'),
      _exports = Directory('$filesDir/shared');

  final Directory _root;
  final Directory _exports;

  Directory _dir(String id) => Directory('${_root.path}/$id');
  File _json(String id) => File('${_dir(id).path}/session.json');
  File audio(String id) => File('${_dir(id).path}/audio.wav');
  File voice(String id, String personId) =>
      File('${_dir(id).path}/voices/$personId.wav');

  Future<void> _last = Future.value();

  /// One file at a time, so nothing is read while it is being replaced.
  Future<T> _inTurn<T>(Future<T> Function() work) {
    final result = _last.then((_) => work());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Writes to a temporary file first, so a crash cannot leave half a file.
  Future<void> _write(File file, Object json) => _inTurn(() async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename(file.path);
  });

  Future<String> _read(File file) => _inTurn(file.readAsString);

  Future<void> save(Session session) async {
    await Directory('${_dir(session.id).path}/voices').create(recursive: true);
    await _write(_json(session.id), session.toJson());
  }

  File _transcript(String id) => File('${_dir(id).path}/transcript.json');

  Future<void> saveTranscript(String id, Transcript transcript) =>
      _write(_transcript(id), transcript.toJson());

  /// Null if there is none yet, or it cannot be read.
  Future<Transcript?> loadTranscript(String id) async {
    try {
      return Transcript.fromJson(
        jsonDecode(await _read(_transcript(id))) as Map<String, dynamic>,
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<Session?> load(String id) async {
    try {
      return Session.fromJson(
        jsonDecode(await _read(_json(id))) as Map<String, dynamic>,
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> delete(String id) async {
    await clearExports();
    final dir = _dir(id);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> deleteVoice(String id, String personId) async {
    final file = voice(id, personId);
    if (await file.exists()) await file.delete();
  }

  /// Writes a file for sharing. Only the latest one is kept, because the app
  /// receiving it may read it later.
  Future<File> export(String name, String content) async {
    await clearExports();
    await _exports.create(recursive: true);
    return File('${_exports.path}/$name').writeAsString(content, flush: true);
  }

  Future<void> clearExports() async {
    if (await _exports.exists()) await _exports.delete(recursive: true);
  }

  /// Finished sessions, newest first. With [rescue], which is only safe at
  /// launch, recordings cut short by a crash are repaired and abandoned drafts
  /// removed, except [keepId], which is still in use.
  Future<List<Session>> loadAll({String? keepId, bool rescue = false}) async {
    if (rescue) await clearExports();
    if (!await _root.exists()) return [];
    final sessions = <Session>[];
    await for (final entry in _root.list()) {
      if (entry is! Directory) continue;
      final id = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (id == keepId) continue;
      final session = await load(id);
      if (session != null && session.finished) {
        sessions.add(session);
        continue;
      }
      if (!rescue) continue;
      final rescued = await _rescue(id, session, entry);
      if (rescued != null) sessions.add(rescued);
    }
    return sessions..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<Session?> _rescue(String id, Session? session, Directory dir) async {
    final length = await repairWav(audio(id));
    if (length == Duration.zero) {
      // Nobody was recorded. Remove the names and voice samples too.
      await delete(id);
      return null;
    }
    final rescued =
        (session ?? Session(id: id, createdAt: (await dir.stat()).modified))
            .copyWith(
              state: SessionState.recorded,
              duration: length,
              recovered: true,
            );
    await save(rescued);
    return rescued;
  }
}
