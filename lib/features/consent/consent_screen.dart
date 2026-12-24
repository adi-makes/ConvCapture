import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/audio/recorder.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';
import '../../core/speech/transcription.dart';
import '../recording/recording_screen.dart';
import 'voice_sheet.dart';

/// Everyone agrees here before the microphone may start. Also used when
/// someone joins a paused recording ([joining]).
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key, this.joining = false});
  final bool joining;
  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _startKey = GlobalKey();
  String? _problem;
  String? _justAgreed;
  bool _busy = false;

  CurrentSessionNotifier get _current =>
      ref.read(currentSessionProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Unpacks the speech models while names are typed, the first time only.
    // The voice sheet copes if it fails.
    ref.read(speechHostProvider).modelDir().ignore();
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final added = await _current.addPerson(name);
    if (!mounted) return;
    setState(() => _problem = added ? null : '$name is already on the list');
    if (!added) return;
    _name.clear();
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: appCurve,
        );
      }
    });
  }

  Future<void> _agree(Person person) async {
    _focus.unfocus();
    final agreed = await showVoiceSheet(context, person);
    if (agreed && mounted) {
      HapticFeedback.lightImpact();
      setState(() => _justAgreed = person.id);
    }
  }

  Future<void> _remove(Person person) async {
    if (person.agreed) {
      final sure = await showAppSheet<bool>(
        context,
        title: 'Remove ${person.name}?',
        message: 'Their agreement and voice sample are deleted.',
        children: [
          PillButton(
            'Remove',
            color: Palette.red,
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      );
      if (sure != true) return;
    }
    await _current.removePerson(person.id);
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final recorder = ref.read(recorderProvider);
      if (await recorder.askMicrophone() != Permission.granted) {
        throw const RecorderException('permission');
      }
      if (widget.joining) {
        final status = await _current.resume();
        if (!status.recording) {
          throw RecorderException(status.reason ?? 'failed');
        }
        if (mounted) Navigator.pop(context);
        return;
      }
      await recorder.askNotifications();
      await _current.start();
      if (!mounted) return;
      final box = _startKey.currentContext!.findRenderObject()! as RenderBox;
      await Navigator.pushReplacement(
        context,
        growFrom<void>(
          context,
          box.localToGlobal(box.size.center(Offset.zero)),
          const RecordingScreen(),
        ),
      );
    } on RecorderException catch (e) {
      if (!mounted) return;
      if (e.reason == 'permission') {
        await showMicrophoneHelp(context, recorder: ref.read(recorderProvider));
      } else {
        setState(() => _problem = recorderProblem(e.reason));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    if (widget.joining) return Navigator.pop(context);
    final session = ref.read(currentSessionProvider);
    if (session != null && session.people.any((p) => p.agreed)) {
      final sure = await showAppSheet<bool>(
        context,
        title: 'Leave without recording?',
        message: 'Names and voice samples you collected are deleted.',
        children: [
          PillButton('Leave', onTap: () => Navigator.pop(context, true)),
          const SizedBox(height: 10),
          PillButton(
            'Stay',
            color: Palette.fill,
            textColor: Palette.black,
            onTap: () => Navigator.pop(context, false),
          ),
        ],
      );
      if (sure != true) return;
    }
    if (mounted) Navigator.pop(context);
    await _current.discard();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(currentSessionProvider);
    final people = session?.people ?? const <Person>[];
    final ready = session?.everyoneAgreed ?? false;
    final waiting = nameList(people.where((p) => !p.agreed).map((p) => p.name));
    final hint =
        _problem ??
        (people.isEmpty
            ? 'Add everyone who is here'
            : ready
            ? 'Everyone has agreed'
            : 'Waiting for $waiting');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: darkStatusIcons,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                const BackBar(),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      const LargeTitle('Ask everyone first'),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 20),
                        child: Text(
                          'We will record this conversation and turn it into '
                          'text. A short voice sample helps put the right name '
                          'on each line. It all stays on this phone unless you '
                          'share it.',
                          style: inter(17, color: Palette.gray),
                        ),
                      ),
                      Group(
                        children: [
                          for (final p in people)
                            _PersonRow(
                              key: ValueKey(p.id),
                              person: p,
                              animate: p.id == _justAgreed,
                              onAgree: () => _agree(p),
                              // Their voice may already be in the recording.
                              onRemove: widget.joining && p.agreed
                                  ? null
                                  : () => _remove(p),
                            ),
                          _AddRow(
                            controller: _name,
                            focus: _focus,
                            onAdd: _add,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  child: Column(
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          hint,
                          textAlign: TextAlign.center,
                          style: inter(
                            15,
                            color: _problem == null
                                ? Palette.gray
                                : Palette.black,
                            weight: _problem == null ? 400 : 600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      PillButton(
                        key: _startKey,
                        widget.joining
                            ? 'Continue recording'
                            : 'Start recording',
                        color: Palette.red,
                        onTap: ready && !_busy ? _start : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.person,
    required this.animate,
    required this.onAgree,
    required this.onRemove,
  });
  final Person person;
  final bool animate;
  final VoidCallback onAgree;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true, // One item per person for screen readers.
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 68),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(person.name, style: inter(17, weight: 600)),
                  if (person.agreed)
                    Text(
                      person.hasVoice ? 'Voice added' : 'No voice sample',
                      style: inter(15, color: Palette.gray),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (person.agreed) ...[
              Tick(animate: animate),
              const SizedBox(width: 6),
              Text(
                'Agreed',
                style: inter(16, weight: 600, color: Palette.green),
              ),
            ] else
              Press(
                label: '${person.name}: I agree',
                onTap: onAgree,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: const ShapeDecoration(
                    color: Palette.black,
                    shape: StadiumBorder(),
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      'I agree',
                      style: inter(16, weight: 600, color: Colors.white),
                    ),
                  ),
                ),
              ),
            if (onRemove == null)
              const SizedBox(width: 10)
            else
              Press(
                label: 'Remove ${person.name}',
                onTap: onRemove,
                child: const SizedBox.square(
                  dimension: 48,
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 17,
                    color: Palette.gray,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _AddRow extends StatelessWidget {
  const _AddRow({
    required this.controller,
    required this.focus,
    required this.onAdd,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            focusNode: focus,
            onSubmitted: (_) => onAdd(),
            // Keeps the keyboard open for the next name.
            onEditingComplete: () {},
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(40)],
            style: inter(17),
            decoration: InputDecoration(
              hintText: 'Add a person',
              hintStyle: inter(17, color: Palette.gray),
              border: InputBorder.none,
            ),
          ),
        ),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: controller,
          builder: (_, _) {
            final on = controller.text.trim().isNotEmpty;
            return Press(
              onTap: on ? onAdd : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: ShapeDecoration(
                  color: on ? Palette.black : Palette.fill,
                  shape: const StadiumBorder(),
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    'Add',
                    style: inter(
                      16,
                      weight: 600,
                      color: on ? Colors.white : Palette.gray,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
}
