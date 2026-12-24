---
name: ui-review
description: Review built ConvoCapture screens from emulator screenshots for visual quality, responsiveness and accessibility.
argument-hint: "[screen]"
---
Screen: $ARGUMENTS (all four if blank)

1. Capture screenshots on the emulator at normal size and with `adb shell settings put system font_scale 1.3`. Restore font_scale to 1.0 afterwards.
2. Have ui-ux-designer compare them with docs/DESIGN.md.
3. Check overflow, 48 dp targets, contrast of 4.5:1 or better, TalkBack labels, and that recording state is never shown by colour alone.
4. Fix confirmed problems, then capture again.

Report before and after, most important first.
