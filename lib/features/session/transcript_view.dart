import 'dart:async';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/audio/player.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';
import '../../core/speech/transcript.dart';
import '../../core/speech/transcription.dart';

/// Read, replay and correct a transcript.
class TranscriptView extends ConsumerStatefulWidget {
  const TranscriptView({
    super.key,
    required this.session,
    required this.footer,
  });
  final Session session;
  final Widget footer;
  @override
  ConsumerState<TranscriptView> createState() => _TranscriptViewState();
}

class _TranscriptViewState extends ConsumerState<TranscriptView> {
  late final Player _player;
  late final StreamSubscription<Playback> _listening;
  Playback _playback = (playing: false, at: Duration.zero);

  /// The line last tapped or being heard.
  int? _selected;
  bool _markedOnly = false;
  String? _problem;

  Session get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _player = ref.read(playerProvider);
    _listening = _player.playback.listen((p) {
      if (p == _playback) return;
      final lines = ref.read(transcriptProvider(_session.id)).value;
      setState(() {
        _playback = p;
        if (p.playing) _selected = lines?.lineAt(p.at);
      });
    });
  }

  @override
  void dispose() {
    _listening.cancel();
    _player.close();
    super.dispose();
  }

  Future<void> _play(Duration from) async {
    final path = ref.read(storeProvider).audio(_session.id).path;
    final ok = await _player.play(path, from);
    if (mounted) {
      setState(() => _problem = ok ? null : 'This recording cannot be played');
    }
  }

  void _toggle() {
    if (_playback.playing) {
      _player.pause();
    } else {
      final ended =
          _playback.at >= _session.duration - const Duration(milliseconds: 300);
      _play(ended ? Duration.zero : _playback.at);
    }
  }

  Future<void> _fix(int index, Line line) async {
    await _player.pause();
    if (!mounted) return;
    final text = await showModalBottomSheet<String>(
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
      builder: (_) => _FixSheet(line.text),
    );
    if (text == null || text == line.text) return;
    await ref
        .read(transcriptionProvider.notifier)
        .edit(_session.id, index, text);
  }

  @override
  Widget build(BuildContext context) {
    final transcript = ref.watch(transcriptProvider(_session.id)).value;
    if (transcript == null) return const SizedBox.expand();
    final marked = {for (final m in _session.marks) ?transcript.lineAt(m)};
    final shown = [
      for (var i = 0; i < transcript.lines.length; i++)
        if (!_markedOnly || marked.contains(i)) i,
    ];
    final people = _session.people.length;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.list(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            _session.title,
                            style: inter(28, weight: 700, height: 1.12),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            dayName(_session.createdAt, DateTime.now()),
                            roughLength(_session.duration),
                            if (people > 0)
                              people == 1 ? '1 person' : '$people people',
                          ].join(', '),
                          style: inter(15, color: Palette.gray),
                        ),
                        if (_session.recovered)
                          Text(
                            'The app closed while recording. Everything up to '
                            'that point was saved.',
                            style: inter(15, color: Palette.gray),
                          ),
                      ],
                    ),
                  ),
                  if (transcript.lines.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(
                        'No speech was found in this recording.',
                        style: inter(18, height: 1.45),
                      ),
                    )
                  else if (marked.isNotEmpty)
                    _Filter(
                      markedOnly: _markedOnly,
                      onChanged: (v) => setState(() => _markedOnly = v),
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              sliver: SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (_, n) {
                  final i = shown[n];
                  final line = transcript.lines[i];
                  return _LineTile(
                    key: ValueKey(i),
                    line: line,
                    marked: marked.contains(i),
                    selected: i == _selected,
                    onPlay: () {
                      setState(() => _selected = i);
                      _play(line.start);
                    },
                    onFix: () => _fix(i, line),
                  );
                },
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 120 + bottom),
              sliver: SliverToBoxAdapter(child: widget.footer),
            ),
          ],
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: 16 + bottom,
          child: _PlayerBar(
            playback: _playback,
            length: _session.duration,
            problem: _problem,
            onToggle: _toggle,
          ),
        ),
      ],
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({
    super.key,
    required this.line,
    required this.marked,
    required this.selected,
    required this.onPlay,
    required this.onFix,
  });
  final Line line;
  final bool marked;
  final bool selected;
  final VoidCallback onPlay;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Duration(milliseconds: reduceMotion(context) ? 0 : 350),
    margin: const EdgeInsets.symmetric(vertical: 1),
    decoration: BoxDecoration(
      color: marked ? Palette.mint : Palette.mint.withAlpha(0),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        width: 2,
        color: selected ? Palette.black : const Color(0x00000000),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Press(
          onTap: onPlay,
          shrink: false,
          label:
              '${marked ? 'Marked. ' : ''}${line.text}. '
              'Play from ${clock(line.start)}',
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.fromLTRB(12, 10, 12, selected ? 0 : 10),
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (marked) ...[
                      const Icon(
                        CupertinoIcons.bookmark_fill,
                        size: 14,
                        color: Palette.green,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      clock(line.start),
                      style: inter(
                        15,
                        weight: marked ? 600 : 400,
                        color: marked ? Palette.green : Palette.gray,
                      ),
                    ),
                  ],
                ),
                Text(line.text, style: inter(18, height: 1.45)),
              ],
            ),
          ),
        ),
        if (selected)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: LinkButton('Fix the text', onTap: onFix),
          ),
      ],
    ),
  );
}

class _Filter extends StatelessWidget {
  const _Filter({required this.markedOnly, required this.onChanged});
  final bool markedOnly;
  final ValueChanged<bool> onChanged;

  Widget _side(String text, bool value) => Expanded(
    child: Press(
      onTap: () => onChanged(value),
      shrink: false,
      selected: markedOnly == value,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        child: Text(text, style: inter(15, weight: 600)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(3),
    decoration: const ShapeDecoration(
      color: Palette.fill,
      shape: StadiumBorder(),
    ),
    child: Stack(
      children: [
        Positioned.fill(
          child: AnimatedAlign(
            duration: Duration(milliseconds: reduceMotion(context) ? 0 : 400),
            curve: appCurve,
            alignment: markedOnly
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: const FractionallySizedBox(
              widthFactor: .5,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: Colors.white,
                  shape: StadiumBorder(),
                  shadows: [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Row(children: [_side('Everything', false), _side('Marked', true)]),
      ],
    ),
  );
}

class _PlayerBar extends StatelessWidget {
  const _PlayerBar({
    required this.playback,
    required this.length,
    required this.problem,
    required this.onToggle,
  });
  final Playback playback;
  final Duration length;
  final String? problem;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(
      shape: StadiumBorder(),
      shadows: [
        BoxShadow(
          color: Color(0x24000000),
          blurRadius: 34,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: ClipRSuperellipse(
      borderRadius: BorderRadius.circular(40),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          color: const Color(0xE6FFFFFF),
          padding: const EdgeInsets.fromLTRB(9, 9, 22, 9),
          child: Row(
            children: [
              Press(
                label: playback.playing ? 'Pause' : 'Play',
                onTap: onToggle,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: Palette.black,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    playback.playing
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    size: 24,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              if (problem != null)
                Expanded(child: Text(problem!, style: inter(15, weight: 600)))
              else ...[
                Expanded(
                  child: ExcludeSemantics(
                    child: LinearProgressIndicator(
                      value: length == Duration.zero
                          ? 0
                          : (playback.at.inMilliseconds / length.inMilliseconds)
                                .clamp(0, 1),
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                      color: Palette.black,
                      backgroundColor: Palette.fill,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Text(
                    clock(playback.at),
                    style: inter(15, weight: 500),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _FixSheet extends StatefulWidget {
  const _FixSheet(this.text);
  final String text;
  @override
  State<_FixSheet> createState() => _FixSheetState();
}

class _FixSheetState extends State<_FixSheet> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppSheet(
    title: 'Fix the text',
    children: [
      TextField(
        controller: _text,
        autofocus: true,
        minLines: 2,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        style: inter(18, height: 1.45),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(width: 2),
          ),
        ),
      ),
      const SizedBox(height: 12),
      ListenableBuilder(
        listenable: _text,
        builder: (context, _) {
          final text = _text.text.trim();
          return PillButton(
            'Save',
            onTap: text.isEmpty ? null : () => Navigator.pop(context, text),
          );
        },
      ),
    ],
  );
}
