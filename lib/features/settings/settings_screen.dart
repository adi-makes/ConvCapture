import 'package:material_ui/material_ui.dart';

import '../../app/widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
      children: [
        const LargeTitle('Settings'),
        const Group(
          children: [
            GroupRow(
              title: 'Works without internet',
              detail: 'Recordings stay on this phone',
              trailing: Tick(),
            ),
          ],
        ),
        const GroupLabel('About'),
        Group(
          children: [
            GroupRow(
              title: 'Licences and credits',
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'ConvoCapture',
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
