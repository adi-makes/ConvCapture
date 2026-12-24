import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';
import '../../core/speech/export.dart';
import '../../core/speech/transcription.dart';
import 'transcript_view.dart';

/// One conversation: its transcript, or how far along that is.
class SessionScreen extends ConsumerWidget {
  const SessionScreen({super.key, required this.session});
  final Session session;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final sure = await showAppSheet<bool>(
      context,
      title: 'Delete this conversation?',
      message:
          'The recording, transcript, names and voice samples are removed '
          'from this phone. This cannot be undone.',
      children: [
        PillButton(
          'Delete',
          color: Palette.red,
          onTap: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: 10),
        PillButton(
          'Keep it',
          color: Palette.fill,
          textColor: Palette.black,
          onTap: () => Navigator.pop(context, false),
        ),
      ],
    );
    if (sure != true) return;
    await ref.read(sessionsProvider.notifier).delete(session.id);
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Session session,
    Person person,
  ) async {
    final name = await showTextSheet(
      context,
      title: 'Fix the name',
      text: person.name,
      isName: true,
    );
    if (name == null || name == person.name) return;
    await ref.read(sessionsProvider.notifier).rename(session, person.id, name);
  }

  Widget _shareButton(BuildContext context, WidgetRef ref, Session session) =>
      Press(
        onTap: () => _share(context, ref, session),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.share, size: 22),
              const SizedBox(width: 6),
              Text('Share', style: inter(17, weight: 600)),
            ],
          ),
        ),
      );

  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    Session session,
  ) async {
    Widget row(String title, String detail, ExportFormat format) => GroupRow(
      title: title,
      detail: detail,
      onTap: () => Navigator.pop(context, format),
    );
    final format = await showAppSheet<ExportFormat>(
      context,
      title: 'Share transcript',
      message:
          'Choose a format, then where to send it. The recording is not '
          'included.',
      children: [
        Group(
          children: [
            row('Text', 'Opens anywhere', ExportFormat.text),
            row('Web page', 'Best for reading', ExportFormat.webPage),
            row('Markdown', 'For notes apps', ExportFormat.markdown),
          ],
        ),
      ],
    );
    if (format == null) return;
    final store = ref.read(storeProvider);
    final transcript = await store.loadTranscript(session.id);
    if (transcript == null) return;
    final file = await store.export(
      exportName(session, format),
      exportTranscript(session, transcript, format),
    );
    await ref.read(speechHostProvider).share(file.path, format.mimeType);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session =
        ref
            .watch(sessionsProvider)
            .value
            ?.where((s) => s.id == this.session.id)
            .firstOrNull ??
        this.session;
    final ready = session.state == SessionState.ready;
    final footer = _Details(
      session,
      onDelete: () => _delete(context, ref),
      // While it is being written, the queue owns the saved details.
      onRename: ready ? (p) => _rename(context, ref, session, p) : null,
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            BackBar(action: ready ? _shareButton(context, ref, session) : null),
            Expanded(
              child: AnimatedSwitcher(
                duration: Duration(
                  milliseconds: reduceMotion(context) ? 0 : 240,
                ),
                child: ready
                    ? TranscriptView(session: session, footer: footer)
                    : _NotReady(session: session, footer: footer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Progress, or what went wrong.
class _NotReady extends ConsumerWidget {
  const _NotReady({required this.session, required this.footer});
  final Session session;
  final Widget footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = session.state == SessionState.failed;
    final writing = ref.watch(transcriptionProvider);
    final mine = writing?.sessionId == session.id;
    final progress = mine ? writing!.progress : null;
    final (title, message) = switch (progress) {
      _ when failed => (
        'The transcript stopped',
        'Your recording is safe. Close other apps, check that the phone has '
            '1 GB of free space, and try again.',
      ),
      _ when !mine => (
        'Waiting for its turn',
        'Your recording is saved. The transcript is written after the one '
            'before it.',
      ),
      null => (
        'Getting ready',
        'Your recording is saved. This takes longer the first time.',
      ),
      _ => (
        'Writing your transcript',
        'Your recording is saved. You can leave this screen.',
      ),
    };
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        24,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (!failed) ...[
          Center(child: _Ring(progress ?? 0)),
          const SizedBox(height: 30),
        ],
        Semantics(
          liveRegion: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: inter(26, weight: 700, height: 1.15),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Text(
            session.recovered && !failed
                ? 'The app closed while recording. Everything up to that '
                      'point was saved.'
                : message,
            textAlign: TextAlign.center,
            style: inter(17, color: Palette.gray),
          ),
        ),
        if (failed)
          PillButton(
            'Try again',
            onTap: () =>
                ref.read(transcriptionProvider.notifier).retry(session),
          ),
        footer,
      ],
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring(this.progress);
  final double progress;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: progress),
    duration: Duration(milliseconds: reduceMotion(context) ? 0 : 500),
    builder: (_, value, _) => Semantics(
      label: 'Writing your transcript',
      value: '${(progress * 100).round()}%',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 176,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CircularProgressIndicator(
              value: value,
              strokeWidth: 10,
              strokeCap: StrokeCap.round,
              color: Palette.green,
              backgroundColor: Palette.fill,
            ),
            Center(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: Text(
                  '${(value * 100).round()}%',
                  style: inter(38, weight: 700),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Who agreed, and delete.
class _Details extends StatelessWidget {
  const _Details(
    this.session, {
    required this.onDelete,
    required this.onRename,
  });
  final Session session;
  final VoidCallback onDelete;
  final ValueChanged<Person>? onRename;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (session.people.isNotEmpty) ...[
        const GroupLabel('Everyone who agreed'),
        Group(
          children: [
            for (final p in session.people)
              GroupRow(
                title: p.name,
                detail: p.hasVoice ? 'Voice added' : 'No voice sample',
                trailing: const Tick(),
                onTap: onRename == null ? null : () => onRename!(p),
              ),
          ],
        ),
      ],
      const SizedBox(height: 24),
      Group(
        children: [
          GroupRow(
            title: 'Delete conversation',
            titleColor: Palette.red,
            onTap: onDelete,
          ),
        ],
      ),
    ],
  );
}
