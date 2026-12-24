---
name: debug
description: Find the root cause of a ConvoCapture bug, crash or build failure and apply a verified fix.
argument-hint: "[symptom]"
---
Symptom: $ARGUMENTS

1. Reproduce it and keep the exact error. Use `adb logcat -d -s flutter AndroidRuntime` for crashes.
2. Narrow it: Dart, plugin, Android service, or model file.
3. Name the cause and the evidence before changing anything.
4. Make the smallest fix, then re-run the reproduction.
5. Add a regression test if recordings, consent or deletion were affected.

After two failed fixes, stop and ask principal-architect.
