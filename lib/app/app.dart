import 'package:material_ui/material_ui.dart';

import '../features/recording/recording_screen.dart';
import 'shell.dart';
import 'theme.dart';

class ConvoCaptureApp extends StatelessWidget {
  const ConvoCaptureApp({super.key, this.recordingNow = false});

  /// A recording kept running while the app was closed.
  final bool recordingNow;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ConvoCapture',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    onGenerateRoute: (_) =>
        MaterialPageRoute<void>(builder: (_) => const Shell()),
    onGenerateInitialRoutes: (_) => [
      MaterialPageRoute<void>(builder: (_) => const Shell()),
      if (recordingNow)
        MaterialPageRoute<void>(builder: (_) => const RecordingScreen()),
    ],
  );
}
