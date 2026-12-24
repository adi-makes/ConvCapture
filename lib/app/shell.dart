import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoIcons, CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/providers.dart';
import '../features/consent/consent_screen.dart';
import '../features/home/home_screen.dart';
import '../features/settings/settings_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The two main screens with the floating dock.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  bool _settings = false;
  bool _opening = false;

  Future<void> _record() async {
    if (_opening) return;
    _opening = true;
    try {
      await ref.read(currentSessionProvider.notifier).begin();
      if (!mounted) return;
      await Navigator.push(
        context,
        CupertinoPageRoute<void>(builder: (_) => const ConsentScreen()),
      );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkStatusIcons,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            AnimatedSwitcher(
              duration: Duration(milliseconds: reduceMotion(context) ? 0 : 240),
              child: _settings
                  ? const SettingsScreen(key: ValueKey('settings'))
                  : const HomeScreen(key: ValueKey('home')),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                minimum: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                child: _Dock(
                  settings: _settings,
                  onHome: () => setState(() => _settings = false),
                  onRecord: _record,
                  onSettings: () => setState(() => _settings = true),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.settings,
    required this.onHome,
    required this.onRecord,
    required this.onSettings,
  });
  final bool settings;
  final VoidCallback onHome;
  final VoidCallback onRecord;
  final VoidCallback onSettings;

  Widget _tab(String text, IconData icon, bool on, VoidCallback onTap) {
    final color = on ? Palette.black : Palette.gray;
    return Expanded(
      child: Press(
        onTap: onTap,
        selected: on,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          height: 60,
          decoration: ShapeDecoration(
            color: on ? Palette.background : Palette.background.withAlpha(0),
            shape: const StadiumBorder(),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: color),
              const SizedBox(height: 2),
              Text(text, style: inter(12, weight: 600, color: color)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Dock labels are supporting text for icons, so they stop growing early.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: DecoratedBox(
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
            borderRadius: BorderRadius.circular(60),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                color: const Color(0xE6FFFFFF),
                padding: const EdgeInsets.all(7),
                child: Row(
                  children: [
                    _tab(
                      'Conversations',
                      CupertinoIcons.chat_bubble,
                      !settings,
                      onHome,
                    ),
                    const SizedBox(width: 6),
                    Press(
                      onTap: onRecord,
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: const BoxDecoration(
                          color: Palette.red,
                          shape: BoxShape.circle,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              CupertinoIcons.mic,
                              size: 28,
                              color: Colors.white,
                            ),
                            Text(
                              'Record',
                              style: inter(
                                12,
                                weight: 600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _tab(
                      'Settings',
                      CupertinoIcons.slider_horizontal_3,
                      settings,
                      onSettings,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
