import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoIcons, CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/audio/recorder.dart';
import '../../core/providers.dart';
import '../consent/consent_screen.dart';
import '../consent/voice_sheet.dart';
import '../session/session_screen.dart';

/// The whole phone is the recording light: red while the microphone is on,
/// black while it is off.
class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key});
  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen> {
  late final Recorder _recorder = ref.read(recorderProvider);
  late final StreamSubscription<RecorderStatus> _listening;
  RecorderStatus _status = const RecorderStatus(active: true, recording: true);
  List<double> _levels = const [];
  final _meter = SoundMeter();
  String? _toast;
  Timer? _toastTimer;
  bool _busy = false;

  CurrentSessionNotifier get _current =>
      ref.read(currentSessionProvider.notifier);

  @override
  void initState() {
    super.initState();
    _recorder.keepScreenOn(true);
    _listening = _recorder.recording.listen((s) {
      setState(() {
        _status = s;
        _levels = s.recording
            ? [_meter.add(s.level), ..._levels.take(13)]
            : const [];
      });
    });
  }

  @override
  void dispose() {
    _listening.cancel();
    _toastTimer?.cancel();
    _recorder.keepScreenOn(false);
    super.dispose();
  }

  void _say(String text) {
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  Future<void> _once(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  Future<void> _pauseOrResume() => _once(() async {
    HapticFeedback.lightImpact();
    if (_status.recording) return _current.pause();
    if (!(ref.read(currentSessionProvider)?.everyoneAgreed ?? false)) {
      return _askNewPerson();
    }
    final status = await _current.resume();
    if (!status.recording) _say('Still not available. Try again');
  });

  Future<void> _mark() async {
    HapticFeedback.lightImpact();
    await _current.mark(_status.elapsed);
    _say('Moment marked');
  }

  Future<void> _stop() => _once(() async {
    HapticFeedback.mediumImpact();
    final done = await _current.stop();
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      CupertinoPageRoute<void>(builder: (_) => SessionScreen(session: done)),
    );
  });

  Future<void> _askNewPerson() => Navigator.push(
    context,
    CupertinoPageRoute<void>(
      builder: (_) => const ConsentScreen(joining: true),
    ),
  );

  /// Pauses while people sort it out, so nobody is recorded in between.
  Future<void> _peopleChanged() => _once(() async {
    final wasRecording = _status.recording;
    await _current.pause();
    if (!mounted) return;
    final choice = await showAppSheet<String>(
      context,
      title: 'Someone joined or left?',
      message: 'Recording is paused while you sort this out.',
      children: [
        Group(
          children: [
            GroupRow(
              title: 'Someone joined',
              detail: 'Ask them to agree, then carry on',
              onTap: () => Navigator.pop(context, 'joined'),
            ),
            GroupRow(
              title: 'Stop and delete',
              detail: 'If someone changed their mind',
              titleColor: Palette.red,
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        PillButton(
          wasRecording ? 'Keep recording' : 'Close',
          color: Palette.fill,
          textColor: Palette.black,
          onTap: () => Navigator.pop(context),
        ),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'joined':
        await _askNewPerson();
      case 'delete':
        await _confirmDelete();
      case _ when wasRecording:
        await _current.resume();
    }
  });

  Future<void> _confirmDelete() async {
    final sure = await showAppSheet<bool>(
      context,
      title: 'Delete this recording?',
      message:
          'Everything recorded so far, the names and the voice samples are '
          'removed. This cannot be undone.',
      children: [
        PillButton(
          'Delete',
          color: Palette.red,
          onTap: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: 10),
        PillButton(
          'Go back',
          color: Palette.fill,
          textColor: Palette.black,
          onTap: () => Navigator.pop(context, false),
        ),
      ],
    );
    if (sure != true || !mounted) return;
    await _current.discard();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final on = _status.recording;
    final people = ref.watch(currentSessionProvider)?.people ?? const [];
    final still = reduceMotion(context);
    final below = on
        ? '${nameList(people.where((p) => p.agreed).map((p) => p.name))} agreed'
        : _status.reason != null
        ? '${recorderProblem(_status.reason!)}. Nothing is being recorded'
        : 'Nothing is being recorded';

    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: lightStatusIcons,
        child: Scaffold(
          backgroundColor: Palette.black,
          body: AnimatedContainer(
            duration: Duration(milliseconds: still ? 0 : 500),
            curve: appCurve,
            color: on ? Palette.red : Palette.black,
            child: SafeArea(
              child: Stack(
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              children: [
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    on ? 'Recording' : 'Paused',
                                    style: inter(
                                      28,
                                      weight: 600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                MediaQuery.withNoTextScaling(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      clock(_status.elapsed),
                                      style: inter(
                                        92,
                                        weight: 700,
                                        height: 1.15,
                                        color: Colors.white,
                                      ).copyWith(letterSpacing: -4),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 26),
                                SoundBars(levels: _levels, color: Colors.white),
                                const SizedBox(height: 26),
                                Text(
                                  below,
                                  textAlign: TextAlign.center,
                                  style: inter(17, color: Colors.white),
                                ),
                                LinkButton(
                                  'Someone joined or left?',
                                  color: Colors.white,
                                  onTap: _peopleChanged,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Control(
                              on ? 'Pause' : 'Resume',
                              on
                                  ? CupertinoIcons.pause_fill
                                  : CupertinoIcons.mic,
                              onTap: _pauseOrResume,
                            ),
                            _Control(
                              'Stop',
                              CupertinoIcons.stop_fill,
                              onTap: _stop,
                              solid: true,
                              iconColor: on ? Palette.red : Palette.black,
                            ),
                            _Control(
                              'Mark',
                              CupertinoIcons.bookmark,
                              onTap: on ? _mark : null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  _Toast(_toast),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Control extends StatelessWidget {
  const _Control(
    this.text,
    this.icon, {
    required this.onTap,
    this.solid = false,
    this.iconColor = Colors.white,
  });
  final String text;
  final IconData icon;
  final VoidCallback? onTap;
  final bool solid;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? .5 : 1,
    child: Press(
      onTap: onTap,
      child: SizedBox(
        width: 100,
        child: Column(
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: solid ? Colors.white : const Color(0x2EFFFFFF),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: iconColor),
            ),
            const SizedBox(height: 9),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Text(
                text,
                style: inter(16, weight: 600, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Toast extends StatelessWidget {
  const _Toast(this.text);
  final String? text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: Duration(milliseconds: reduceMotion(context) ? 0 : 340),
      switchInCurve: appCurve,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -1),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: text == null
          ? const SizedBox.shrink()
          : Container(
              key: ValueKey(text),
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: const ShapeDecoration(
                color: Colors.white,
                shape: StadiumBorder(),
              ),
              child: Semantics(
                liveRegion: true,
                child: Text(text!, style: inter(16, weight: 600)),
              ),
            ),
    ),
  );
}
