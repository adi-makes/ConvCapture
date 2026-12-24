import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/providers.dart';
import '../../core/sessions/session.dart';

enum _Action { rename, delete }

/// Three dots, wherever a conversation is shown.
class MoreButton extends StatelessWidget {
  const MoreButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    // Without this, its area for TalkBack is the whole row it sits in.
    container: true,
    child: Press(
      label: label,
      onTap: onTap,
      child: const SizedBox.square(
        dimension: 48,
        child: Icon(CupertinoIcons.ellipsis, size: 22),
      ),
    ),
  );
}

/// Rename or delete. True if the conversation is gone.
Future<bool> showSessionActions(
  BuildContext context,
  WidgetRef ref,
  Session session,
) async {
  final action = await showAppSheet<_Action>(
    context,
    title: session.title,
    children: [
      Group(
        children: [
          GroupRow(
            title: 'Rename',
            opens: false,
            trailing: const Icon(CupertinoIcons.pencil, size: 22),
            onTap: () => Navigator.pop(context, _Action.rename),
          ),
          GroupRow(
            title: 'Delete',
            titleColor: Palette.red,
            opens: false,
            trailing: const Icon(
              CupertinoIcons.trash,
              size: 22,
              color: Palette.red,
            ),
            onTap: () => Navigator.pop(context, _Action.delete),
          ),
        ],
      ),
    ],
  );
  if (!context.mounted) return false;
  switch (action) {
    case null:
      return false;
    case _Action.delete:
      return confirmDelete(context, ref, session);
    case _Action.rename:
      final name = await showTextSheet(
        context,
        title: 'Rename conversation',
        text: session.title,
        isName: true,
      );
      if (name != null && name != session.title) {
        await ref.read(sessionsProvider.notifier).rename(session.id, name);
      }
      return false;
  }
}

/// Asks first. True if the conversation was deleted.
Future<bool> confirmDelete(
  BuildContext context,
  WidgetRef ref,
  Session session,
) async {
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
  if (sure != true) return false;
  await ref.read(sessionsProvider.notifier).delete(session.id);
  return true;
}
