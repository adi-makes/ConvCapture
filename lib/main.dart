import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/audio/recorder.dart';
import 'core/providers.dart';
import 'core/sessions/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final container = ProviderContainer(
    overrides: [
      storeProvider.overrideWithValue(
        SessionStore(await NativeRecorder.filesDir()),
      ),
    ],
  );
  // Must come before the session list loads: that repairs unfinished
  // recordings, and one may still be running.
  final running = await container
      .read(currentSessionProvider.notifier)
      .reconnect();
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: ConvoCaptureApp(recordingNow: running),
    ),
  );
}
