---
name: test
description: Run the relevant ConvoCapture tests, or the full check at a milestone.
argument-hint: "[area | all]"
---
Scope: $ARGUMENTS

- Small change: `flutter test test/<matching file>`.
- Milestone or `all`: `node tool/verify.mjs`.
- Emulator: start AVD `ConvoCapture_Test`, then `flutter run -d emulator-5554`. Do not use the user's other AVD.
- The user's phone is shared with other work. Ask before using it, and batch phone checks.

Report real failures verbatim. Say which checks ran on the emulator and which need the phone.
