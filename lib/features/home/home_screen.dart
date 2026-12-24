import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoIcons, CupertinoPageRoute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';
import '../../core/speech/transcription.dart';
import '../session/session_actions.dart';
import '../session/session_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(sessionsProvider);
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
        children: [
          const LargeTitle('Conversations'),
          ...switch (sessions) {
            AsyncData(:final value) when value.isEmpty => [
              const _Note('Tap Record to capture your first conversation.'),
            ],
            AsyncData(:final value) => _list(value),
            AsyncError() => [
              const _Note('Your conversations could not be opened.'),
              PillButton(
                'Try again',
                onTap: () => ref.invalidate(sessionsProvider),
              ),
            ],
            _ => const [],
          },
        ],
      ),
    );
  }

  List<Widget> _list(List<Session> all) {
    final now = DateTime.now();
    final query = _query.trim().toLowerCase();
    // Only read once someone searches.
    final texts = query.isEmpty
        ? const <String, String>{}
        : ref.watch(transcriptTextsProvider).value ?? const {};
    final writing = ref.watch(transcriptionProvider)?.sessionId;
    final days = <String, List<Session>>{};
    for (final s in all) {
      final day = dayName(s.createdAt, now);
      if ('$day ${s.title} ${s.names} ${texts[s.id] ?? ''}'
          .toLowerCase()
          .contains(query)) {
        days.putIfAbsent(day, () => []).add(s);
      }
    }
    return [
      _Search(onChanged: (q) => setState(() => _query = q)),
      if (days.isEmpty) const _Note('No conversations match your search.'),
      for (final MapEntry(key: day, value: sessions) in days.entries) ...[
        GroupLabel(day),
        Group(
          children: [
            for (final s in sessions)
              _Row(
                session: s,
                writing: s.id == writing,
                onMore: () => showSessionActions(context, ref, s),
              ),
          ],
        ),
      ],
    ];
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 20),
    child: Text(text, style: inter(17, color: Palette.gray)),
  );
}

class _Search extends StatelessWidget {
  const _Search({required this.onChanged});
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => TextField(
    onChanged: onChanged,
    onTapOutside: (_) => FocusScope.of(context).unfocus(),
    textInputAction: TextInputAction.search,
    style: inter(17),
    decoration: InputDecoration(
      hintText: 'Search',
      hintStyle: inter(17, color: Palette.gray),
      prefixIcon: const Icon(
        CupertinoIcons.search,
        size: 20,
        color: Palette.gray,
      ),
      filled: true,
      fillColor: Palette.fill,
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(width: 2),
      ),
    ),
  );
}

/// One conversation. Holding it opens the same choices as the three dots.
class _Row extends StatelessWidget {
  const _Row({
    required this.session,
    required this.writing,
    required this.onMore,
  });
  final Session session;
  final bool writing;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: GestureDetector(
          onLongPress: onMore,
          excludeFromSemantics: true,
          child: GroupRow(
            title: session.title,
            detail: switch (session.state) {
              SessionState.recorded =>
                writing
                    ? 'Writing the transcript'
                    : 'Waiting for its transcript',
              SessionState.failed => 'No transcript yet. Tap to try again',
              _ => session.names,
            },
            opens: false,
            trailing: Text(
              roughLength(session.duration),
              style: inter(15, color: Palette.gray),
            ),
            onTap: () => Navigator.push(
              context,
              CupertinoPageRoute<void>(
                builder: (_) => SessionScreen(session: session),
              ),
            ),
          ),
        ),
      ),
      MoreButton(label: 'More for ${session.title}', onTap: onMore),
      const SizedBox(width: 4),
    ],
  );
}
