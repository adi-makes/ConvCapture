import 'dart:async';
import 'dart:math';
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

  /// Where the finger is, or just was: the player needs a moment to follow.
  Duration? _drag;
  bool _dragging = false;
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
        if (_drag case final to? when !_dragging) {
          if ((p.at - to).abs() < const Duration(seconds: 1)) _drag = null;
        }
        if (_drag != null) return;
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

  void _slide(Duration to) => setState(() {
    _dragging = true;
    _drag = to;
    _selected = ref.read(transcriptProvider(_session.id)).value?.lineAt(to);
  });

  Future<void> _drop(Duration to) async {
    _dragging = false;
    if (_playback.playing) {
      await _play(to);
    } else {
      final path = ref.read(storeProvider).audio(_session.id).path;
      await _player.seek(path, to);
    }
    // In case the player settles elsewhere, such as at the very end.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted && !_dragging) setState(() => _drag = null);
  }

  Future<void> _fix(int index, Line line) async {
    await _player.pause();
    if (!mounted) return;
    final text = await showTextSheet(
      context,
      title: 'Fix the text',
      text: line.text,
    );
    if (text == null || text == line.text) return;
    await ref
        .read(transcriptionProvider.notifier)
        .edit(_session.id, index, (l) => l.withText(text));
  }

  Future<void> _name(int index, Line line) async {
    final choice = await showAppSheet<({String? person})>(
      context,
      title: 'Who said this?',
      message: line.text.length > 90
          ? '${line.text.substring(0, 90)}…'
          : line.text,
      children: [
        Group(
          children: [
            for (final p in _session.people)
              GroupRow(
                title: p.name,
                opens: false,
                trailing: p.id == line.speaker ? const Tick() : null,
                onTap: () => Navigator.pop(context, (person: p.id)),
              ),
            GroupRow(
              title: 'Not sure',
              opens: false,
              trailing: line.speaker == null ? const Tick() : null,
              onTap: () => Navigator.pop(context, (person: null)),
            ),
          ],
        ),
      ],
    );
    if (choice == null || choice.person == line.speaker) return;
    await ref
        .read(transcriptionProvider.notifier)
        .edit(_session.id, index, (l) => l.saidBy(choice.person));
  }

  @override
  Widget build(BuildContext context) {
    final transcript = ref.watch(transcriptProvider(_session.id)).value;
    if (transcript == null) return const SizedBox.expand();
    final marked = transcript.markedBy(_session.marks);
    final names = {for (final p in _session.people) p.id: p.name};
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
                    name: names.isEmpty
                        ? null
                        : names[line.speaker] ?? 'Unknown',
                    follows:
                        names.isNotEmpty &&
                        n > 0 &&
                        shown[n - 1] == i - 1 &&
                        transcript.lines[i - 1].speaker == line.speaker,
                    onName: () => _name(i, line),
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
            playing: _playback.playing,
            at: _drag ?? _playback.at,
            onSlide: _slide,
            onDrop: _drop,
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
    required this.name,
    required this.follows,
    required this.onName,
    required this.marked,
    required this.selected,
    required this.onPlay,
    required this.onFix,
  });
  final Line line;

  /// Null when nobody's name was saved.
  final String? name;

  /// The same person goes on speaking, so the name is not repeated.
  final bool follows;
  final VoidCallback onName;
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
        if (!follows || marked)
          Row(
            mainAxisAlignment: name == null
                ? MainAxisAlignment.start
                : MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (name != null)
                Flexible(
                  child: Press(
                    onTap: onName,
                    shrink: false,
                    label: 'Said by $name. Change',
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: 48,
                        minWidth: 56,
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        name!,
                        style: inter(
                          15,
                          weight: 600,
                          color: line.speaker == null
                              ? Palette.gray
                              : Palette.black,
                        ),
                      ),
                    ),
                  ),
                ),
              // The time also plays the line, but the text says so already.
              ExcludeSemantics(
                child: Press(
                  onTap: onPlay,
                  shrink: false,
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: name == null ? 36 : 48,
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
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
                  ),
                ),
              ),
            ],
          ),
        Press(
          onTap: onPlay,
          shrink: false,
          label:
              '${marked ? 'Marked. ' : ''}${line.text} '
              'Play from ${clock(line.start)}',
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.fromLTRB(
              12,
              follows && !marked ? 8 : 0,
              12,
              selected ? 0 : 10,
            ),
            width: double.infinity,
            child: Text(line.text, style: inter(18, height: 1.45)),
          ),
        ),
        if (selected)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 20,
              children: [
                LinkButton('Fix the text', onTap: onFix),
                if (name != null) LinkButton('Change name', onTap: onName),
              ],
            ),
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
    required this.playing,
    required this.at,
    required this.onSlide,
    required this.onDrop,
    required this.length,
    required this.problem,
    required this.onToggle,
  });
  final bool playing;
  final Duration at;
  final ValueChanged<Duration> onSlide;
  final ValueChanged<Duration> onDrop;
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
                label: playing ? 'Pause' : 'Play',
                onTap: onToggle,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: Palette.black,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    playing
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    size: 24,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (problem != null)
                Expanded(child: Text(problem!, style: inter(15, weight: 600)))
              else ...[
                Expanded(
                  child: SliderTheme(
                    data: const SliderThemeData(
                      trackHeight: 6,
                      activeTrackColor: Palette.black,
                      inactiveTrackColor: Palette.line,
                      thumbColor: Palette.black,
                      overlayColor: Color(0x14000000),
                      thumbShape: RoundSliderThumbShape(
                        enabledThumbRadius: 9,
                        pressedElevation: 0,
                        elevation: 0,
                      ),
                      overlayShape: RoundSliderOverlayShape(overlayRadius: 24),
                      trackShape: RoundedRectSliderTrackShape(),
                    ),
                    child: Slider(
                      max: max(1, length.inMilliseconds.toDouble()),
                      value: min(
                        at.inMilliseconds,
                        length.inMilliseconds,
                      ).toDouble(),
                      onChanged: (v) =>
                          onSlide(Duration(milliseconds: v.round())),
                      onChangeEnd: (v) =>
                          onDrop(Duration(milliseconds: v.round())),
                      semanticFormatterCallback: (v) =>
                          clock(Duration(milliseconds: v.round())),
                    ),
                  ),
                ),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Text.rich(
                    TextSpan(
                      text: clock(at),
                      children: [
                        TextSpan(
                          text: '\n${clock(length)}',
                          style: const TextStyle(color: Palette.gray),
                        ),
                      ],
                    ),
                    semanticsLabel: '${clock(at)} of ${clock(length)}',
                    textAlign: TextAlign.end,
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
