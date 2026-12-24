import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';

/// A saved conversation. The transcript arrives in phase 3.
class SessionScreen extends ConsumerWidget {
  const SessionScreen({super.key, required this.session});
  final Session session;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final sure = await showAppSheet<bool>(
      context,
      title: 'Delete this conversation?',
      message:
          'The recording, names and voice samples are removed from this '
          'phone. This cannot be undone.',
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marks = session.marks;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const BackBar(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  // Keeps "11:55 am" together on one line.
                  LargeTitle(
                    session.title.replaceAll(RegExp(' (?=[ap]m\$)'), '\u00A0'),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                    child: Text(
                      session.recovered
                          ? 'The app closed while recording. Everything up to '
                                'that point was saved.'
                          : 'Your recording is saved. Transcripts are not part '
                                'of this test version yet.',
                      style: inter(17, color: Palette.gray),
                    ),
                  ),
                  Group(
                    children: [
                      GroupRow(
                        title: 'Length',
                        trailing: Text(
                          clock(session.duration),
                          style: inter(17),
                        ),
                      ),
                      GroupRow(
                        title: 'Marked moments',
                        detail: marks.isEmpty
                            ? null
                            : marks.map(clock).join(', '),
                        trailing: Text('${marks.length}', style: inter(17)),
                      ),
                    ],
                  ),
                  if (session.people.isNotEmpty) ...[
                    const GroupLabel('Everyone who agreed'),
                    Group(
                      children: [
                        for (final p in session.people)
                          GroupRow(
                            title: p.name,
                            detail: p.hasVoice
                                ? 'Voice added'
                                : 'No voice sample',
                            trailing: const Tick(),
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
                        onTap: () => _delete(context, ref),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
