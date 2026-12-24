import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/audio/recorder.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';
import '../../core/sessions/session_store.dart';
import '../../core/speech/sentence_follower.dart';
import '../../core/speech/transcription.dart';

/// Turns loudness into sound bars that stay flat until someone speaks. Phones
/// and rooms differ a lot in background noise, so it learns the noise first.
class SoundMeter {
  final _recent = <double>[];
  int _seen = 0;

  /// 0 for the background noise, 1 for a voice close by. Takes one loudness,
  /// 0 to 1, every tenth of a second.
  double add(double loudness) {
    // A microphone starts with a moment of false silence.
    if (++_seen <= 3 || loudness <= 0) return 0;
    final now = 20 * log(loudness) / ln10;
    _recent.add(now);
    if (_recent.length > 100) _recent.removeAt(0);
    final sorted = [..._recent]..sort();
    // Even fast talkers leave gaps, so the quietest tenth is the background.
    final noise = min(sorted[sorted.length ~/ 10], -35.0);
    return ((now - noise - 4) / 18).clamp(0, 1);
  }
}

/// Plain words for why the microphone did not start or stopped by itself.
String recorderProblem(String reason) => switch (reason) {
  'interrupted' => 'A call or another app is using the microphone',
  'storage' => 'The phone is almost full. Free some space to record',
  _ => 'The microphone could not start. Close other apps and try again',
};

Future<void> showMicrophoneHelp(
  BuildContext context, {
  required Recorder recorder,
}) => showAppSheet<void>(
  context,
  title: 'Allow the microphone',
  message:
      'ConvoCapture cannot record without it. Open settings, tap '
      'Permissions, then Microphone, and choose "Allow only while using '
      'the app".',
  children: [
    PillButton(
      'Open settings',
      onTap: () {
        Navigator.pop(context);
        recorder.openSettings();
      },
    ),
  ],
);

/// Takes a spoken agreement that doubles as a voice sample. Returns true once
/// the person has agreed, with or without a sample. Closing it early means no.
Future<bool> showVoiceSheet(BuildContext context, Person person) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x66000000),
      barrierLabel: 'Close',
      sheetAnimationStyle: AnimationStyle(
        duration: Duration(milliseconds: reduceMotion(context) ? 0 : 500),
        reverseDuration: Duration(
          milliseconds: reduceMotion(context) ? 0 : 300,
        ),
        curve: appCurve,
      ),
      builder: (_) => _VoiceSheet(person),
    ) ??
    false;

enum _Step { starting, listening, stopped, done }

class _VoiceSheet extends ConsumerStatefulWidget {
  const _VoiceSheet(this.person);
  final Person person;
  @override
  ConsumerState<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends ConsumerState<_VoiceSheet> {
  /// How much speech is enough; see docs/MODELS.md. A little less will do
  /// from someone who has read the whole sentence.
  static const _needed = Duration(milliseconds: 4500);
  static const _enoughWhenRead = Duration(seconds: 3);

  /// Never cut someone off in the middle of the sentence, up to this much.
  static const _plenty = Duration(seconds: 9);
  static const _pause = Duration(seconds: 1);
  static const _limit = Duration(seconds: 20);

  // Read up front: dispose() needs them, and cannot use ref.
  late final Recorder _recorder;
  late final Session _session;
  late final SessionStore _store;
  late final List<String> _words =
      "I'm ${widget.person.name}. I agree to this conversation being recorded "
              'and turned into text.'
          .split(' ');
  StreamSubscription<RecorderStatus>? _listening;
  StreamSubscription<Heard>? _following;
  SoundMeter _meter = SoundMeter();
  _Step _step = _Step.starting;
  Duration _spoken = Duration.zero;
  Duration _seen = Duration.zero;
  Duration _lastSpoke = Duration.zero;
  int _read = 0;
  List<double> _levels = const [];
  String? _problem;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(recorderProvider);
    _session = ref.read(currentSessionProvider)!;
    _store = ref.read(storeProvider);
    _start();
  }

  @override
  void dispose() {
    _listening?.cancel();
    _following?.cancel();
    if (!_finished) _discard();
    super.dispose();
  }

  Future<void> _discard() async {
    await _recorder.stopSample();
    await _store.deleteVoice(_session.id, widget.person.id);
  }

  Future<void> _start() async {
    setState(() {
      _step = _Step.starting;
      _spoken = _seen = _lastSpoke = Duration.zero;
      _read = 0;
      _meter = SoundMeter();
      _problem = null;
    });
    try {
      if (await _recorder.askMicrophone() != Permission.granted) {
        throw const RecorderException('permission');
      }
      final models = await _models();
      if (!mounted) return;
      await _recorder.startSample(
        _store.voice(_session.id, widget.person.id).path,
      );
      if (models != null) _follow(models);
    } on RecorderException catch (e) {
      if (!mounted) return;
      setState(() {
        _step = _Step.stopped;
        _problem = e.reason == 'permission'
            ? 'permission'
            : recorderProblem(e.reason);
      });
      return;
    }
    if (!mounted) return _discard();
    setState(() => _step = _Step.listening);
    _listening?.cancel();
    _listening = _recorder.sample.listen(_hear);
  }

  /// Null if the speech models cannot be used, for example on a full phone. The
  /// sample is then judged by loudness, and no words light up.
  Future<String?> _models() async {
    try {
      return await ref.read(speechHostProvider).modelDir();
    } on RecorderException {
      return null;
    }
  }

  void _follow(String models) {
    _following?.cancel();
    _following = ref
        .read(sentenceFollowerProvider)
        .follow(
          _store.voice(_session.id, widget.person.id).path,
          modelDir: models,
          words: _words,
        )
        .listen(
          (heard) => setState(() {
            if (heard.speech > _spoken) _lastSpoke = _seen;
            _spoken = heard.speech;
            _read = heard.words;
          }),
          onError: (Object _) => _following = null, // Judge by loudness.
        );
  }

  bool get _enough {
    final quiet = _seen - _lastSpoke >= _pause;
    return _spoken >= _plenty ||
        (_spoken >= _needed && quiet) ||
        (_spoken >= _enoughWhenRead && _read == _words.length);
  }

  void _hear(RecorderStatus s) {
    if (_step != _Step.listening) return;
    if (!s.recording) {
      _stop(
        s.reason == null
            ? 'The sample stopped early'
            : recorderProblem(s.reason!),
      );
      return;
    }
    final bar = _meter.add(s.level);
    setState(() {
      if (_following == null && bar > .15) {
        _spoken += s.elapsed - _seen;
        _lastSpoke = s.elapsed;
      }
      _seen = s.elapsed;
      _levels = [bar, ..._levels.take(13)];
    });
    if (_enough) {
      _save();
    } else if (_seen >= _limit) {
      _stop('We could not hear enough. Hold the phone closer');
    }
  }

  Future<void> _stop(String why) async {
    setState(() {
      _step = _Step.stopped;
      _problem = why;
      _levels = const [];
    });
    _listening?.cancel();
    _following?.cancel();
    await _discard();
  }

  Future<void> _save() async {
    _finished = true;
    setState(() => _step = _Step.done);
    _listening?.cancel();
    _following?.cancel();
    await _recorder.stopSample();
    await ref
        .read(currentSessionProvider.notifier)
        .agree(widget.person.id, hasVoice: true);
    await Future<void>.delayed(const Duration(milliseconds: 850));
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _skip() async {
    _finished = true;
    _listening?.cancel();
    _following?.cancel();
    await _discard();
    await ref
        .read(currentSessionProvider.notifier)
        .agree(widget.person.id, hasVoice: false);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.person.name;
    final needsPermission = _problem == 'permission';
    final quiet =
        _seen > const Duration(seconds: 6) &&
        _spoken < const Duration(milliseconds: 800);
    final again =
        _read == _words.length &&
        _seen - _lastSpoke > const Duration(seconds: 2);
    final status = switch (_step) {
      _Step.starting => 'Getting ready',
      _Step.listening when again => 'Once more, please, a little slower',
      _Step.listening when quiet => 'Speak a little louder',
      _Step.listening => 'Listening',
      _Step.done => 'Thank you, $name',
      _Step.stopped when needsPermission => 'The microphone is not allowed yet',
      _Step.stopped => _problem ?? '',
    };
    return AppSheet(
      title: '$name, say this out loud',
      centered: true,
      children: [
        _Sentence(
          words: _words,
          read: _step == _Step.done ? _words.length : _read,
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 76,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            child: _step == _Step.done
                ? Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Palette.green,
                      shape: BoxShape.circle,
                    ),
                    child: const Tick(
                      size: 44,
                      color: Colors.white,
                      animate: true,
                    ),
                  )
                : SoundBars(levels: _levels, color: Palette.black, height: 72),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: SizedBox(
            width: 200,
            child: LinearProgressIndicator(
              value: (_spoken.inMilliseconds / _needed.inMilliseconds).clamp(
                0,
                1,
              ),
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
              color: Palette.green,
              backgroundColor: Palette.fill,
              semanticsLabel: 'Voice sample',
            ),
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            status,
            textAlign: TextAlign.center,
            style: inter(17, color: Palette.gray),
          ),
        ),
        if (_step == _Step.stopped) ...[
          const SizedBox(height: 16),
          PillButton(
            needsPermission ? 'Open settings' : 'Try again',
            onTap: needsPermission ? _recorder.openSettings : _start,
          ),
        ],
        const SizedBox(height: 4),
        Visibility.maintain(
          visible: _step != _Step.done,
          child: LinkButton(
            'Skip the voice sample',
            onTap: _step == _Step.done ? null : _skip,
          ),
        ),
      ],
    );
  }
}

/// The sentence to read. Words turn green as they are heard.
class _Sentence extends StatelessWidget {
  const _Sentence({required this.words, required this.read});
  final List<String> words;
  final int read;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: read.toDouble()),
    duration: Duration(milliseconds: reduceMotion(context) ? 0 : 260),
    builder: (_, value, _) => Text.rich(
      TextSpan(
        children: [
          for (final (i, word) in words.indexed)
            TextSpan(
              text: i == 0 ? word : ' $word',
              style: TextStyle(
                color: Color.lerp(
                  Palette.black,
                  Palette.green,
                  (value - i).clamp(0, 1),
                ),
              ),
            ),
        ],
      ),
      semanticsLabel: words.join(' '),
      textAlign: TextAlign.center,
      style: inter(24, weight: 600, height: 1.3),
    ),
  );
}
