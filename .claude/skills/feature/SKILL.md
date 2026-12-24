---
name: feature
description: Implement a ConvoCapture feature end to end, from design check to verified on the emulator.
argument-hint: "[feature]"
---
Feature: $ARGUMENTS

1. Read docs/ARCHITECTURE.md and the code nearest the feature. For a new screen, read docs/DESIGN.md; if the screen is not there, run /ui-design first.
2. State the behaviour, the failure cases and the files to change in a few lines.
3. Build data and logic first, then UI. Delegate to flutter-developer only if the work is large enough to repay the handoff.
4. Handle loading, empty, error, permission denied, app killed midway.
5. Test logic that could lose or leak a recording.
6. Run `node tool/verify.mjs`, then see it work on the emulator (see /test).
7. Update docs and CHANGELOG.md if behaviour changed.

Report what works, how it was checked, and what needs a real phone.
